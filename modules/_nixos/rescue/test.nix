# Boots the rescue ISO under UEFI and logs in over SSH from outside the VM.
{
  lib,
  pkgs,
  nixpkgs,
  mkRescue,
  # Modules of the edition to test; the console edition adds none.
  edition ? [ ],
}:
let
  graphical = edition != [ ];
  sshKeys = import "${nixpkgs}/nixos/tests/ssh-keys.nix" pkgs;
  qemu = (import "${nixpkgs}/nixos/lib/qemu-common.nix" { inherit (pkgs) lib stdenv; }).qemuBinary pkgs.qemu_test;
  rescue = mkRescue (edition ++ [
    "${nixpkgs}/nixos/modules/testing/test-instrumentation.nix"
    {
      users.users.deepwatrcreatur.openssh.authorizedKeys.keys = [ sshKeys.snakeOilEd25519PublicKey ];
      # WHY: speed; the test ISO is never written to a stick.
      isoImage.squashfsCompression = "zstd -Xcompression-level 1";
      environment.systemPackages = lib.optional graphical pkgs.glib.bin; # gio
      # The VM reads it from its own store.
      environment.etc."test-smb.conf" = lib.mkIf graphical { source = smbConf; };
    }
  ]);
  # WHY: checked here because test-instrumentation.nix gives root an empty
  # password, so the VM cannot show that the published image has none.
  passwordless = lib.all (
    u:
    lib.all (v: v == null) [
      u.password
      u.hashedPassword
      u.hashedPasswordFile
      u.initialPassword
      u.initialHashedPassword
    ]
  ) (lib.attrValues (mkRescue edition).config.users.users);
  smbConf = pkgs.writeText "smb.conf" ''
    [global]
    map to guest = Bad User
    private dir = /tmp/smb
    lock directory = /tmp/smb
    state directory = /tmp/smb
    cache directory = /tmp/smb
    pid directory = /tmp/smb
    ncalrpc dir = /tmp/smb/ncalrpc
    log file = /tmp/smb/log
    [share]
    path = /srv/share
    guest ok = yes
  '';
  iso = rescue.config.system.build.isoImage;
  startCommand = lib.concatStringsSep " " [
    qemu
    "-m ${if graphical then "6144" else "4096"} -smp 2 -vga ${if graphical then "virtio" else "std"}"
    "-netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22"
    "-device virtio-net-pci,netdev=net0"
    "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}"
    # GOTCHA: must be writable, or OVMF saves its variables as a file on the
    # target disk's ESP and the disk no longer compares equal.
    "-drive if=pflash,format=raw,unit=1,file=vars.fd"
    "-cdrom ${iso}/iso/${rescue.config.image.fileName}"
    # Relative paths: the script creates both files in the VM's state directory.
    "-drive file=target.img,if=none,id=target,format=raw"
    "-device virtio-blk-pci,drive=target,serial=target"
  ];
in
assert passwordless;
pkgs.testers.runNixOSTest {
  name = rescue.config.isoImage.edition;
  nodes = { };
  globalTimeout = 900;
  testScript = ''
    import hashlib
    import os
    import pathlib
    import shutil
    import subprocess

    # A disk like a real target's: an ESP, a Linux home partition and swap, all
    # with the type GUIDs systemd mounts by itself when it is allowed to.
    disk = pathlib.Path("target.img").absolute()
    subprocess.run(["${pkgs.coreutils}/bin/truncate", "-s", "1G", disk], check=True)
    subprocess.run(
        ["${pkgs.util-linux}/bin/sfdisk", disk],
        input="label: gpt\nstart=2048,size=200M,type=U\nsize=400M,type=H\ntype=S\n",
        text=True, check=True,
    )
    subprocess.run(["${pkgs.dosfstools}/bin/mkfs.vfat", "-F", "16", "--offset", "2048", disk, "204800"], check=True)
    subprocess.run(["${pkgs.e2fsprogs}/bin/mkfs.ext4", "-q", "-E", f"offset={(2048 + 200 * 2048) * 512}", disk, "400M"], check=True)

    def digest():
        with open(disk, "rb") as f:
            return hashlib.file_digest(f, "sha256").hexdigest()

    before = digest()

    machine = create_machine("${startCommand}")
    os.makedirs(machine.state_dir, exist_ok=True)
    # The VM starts in its state directory; put the disk where it looks.
    shutil.move(disk, pathlib.Path(machine.state_dir) / "target.img")
    disk = pathlib.Path(machine.state_dir) / "target.img"
    firmware_vars = pathlib.Path(machine.state_dir) / "vars.fd"
    shutil.copyfile("${pkgs.OVMF.variables}", firmware_vars)
    def check():
        machine.start()
        machine.wait_for_unit("multi-user.target")
        machine.wait_for_unit("sshd.service")
        # Nothing in the image pulls it in; it fails unless DHCP gave an address.
        machine.succeed("systemctl start network-online.target")

        with subtest("runs from RAM under UEFI"):
            machine.succeed("test -d /sys/firmware/efi")
            assert machine.succeed("findmnt -no FSTYPE /iso").strip() == "tmpfs"

        with subtest("SSH from outside, passwordless sudo"):
            key = pathlib.Path("id").absolute()
            key.write_text(pathlib.Path("${sshKeys.snakeOilEd25519PrivateKey}").read_text())
            key.chmod(0o600)
            ssh = [
                "${pkgs.openssh}/bin/ssh", "-F", "none", "-p", "2222", "-i", str(key),
                "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
            ]
            who = subprocess.run([*ssh, "deepwatrcreatur@127.0.0.1", "sudo -n id -u"], capture_output=True, text=True)
            assert who.stdout.strip() == "0", who
            root = subprocess.run([*ssh, "root@127.0.0.1", "true"], capture_output=True, text=True)
            assert root.returncode != 0
            assert "(publickey)" in root.stderr, root.stderr

        with subtest("no host key is baked in"):
            machine.fail("find /nix/store -maxdepth 2 -name 'ssh_host_*_key' | grep .")

        with subtest("sees the target disk but leaves it alone"):
            machine.succeed("lsblk -no SERIAL /dev/vda | grep target")
            assert machine.succeed("lsblk -nro MOUNTPOINTS /dev/vda").strip() == ""
            assert machine.succeed("swapon --noheadings --show").strip() == ""
            machine.succeed("blkid -p /dev/vda1 | grep vfat", "blkid -p /dev/vda2 | grep ext4")

        with subtest("recovery tools run"):
            machine.succeed("sgdisk -p /dev/vda", "smartctl --version", "nvme version", "partclone.vfat --version")
            for tool in ["apfs-fuse", "apfsck", "smbclient", "mount.cifs", "ddrescue", "b3sum", "mdadm", "vgchange"]:
                machine.succeed(f"sudo which {tool}")

    # In the desktop session, start each tool the way its menu entry would and
    # wait for its window.
    def check_desktop():
        machine.wait_until_succeeds("ls /run/user/1000/sway-ipc.*.sock")
        swaymsg = (
            "sudo -u deepwatrcreatur env XDG_RUNTIME_DIR=/run/user/1000 "
            "swaymsg -s $(ls /run/user/1000/sway-ipc.*.sock) "
        )
        machine.wait_until_succeeds("pgrep -u deepwatrcreatur waybar")
        for command, app_id in [
            ("thunar", "thunar"),
            ("gnome-disks", "gnome-disks"),
            ("firefox", "firefox"),
        ]:
            with subtest(f"{command} opens a window"):
                machine.succeed(f"{swaymsg} exec {command}")
                machine.wait_until_succeeds(
                    f"{swaymsg} -t get_tree | jq -e '[.. | .app_id? // empty | ascii_downcase | select(contains(\"{app_id}\"))] | length > 0'",
                    timeout=120,
                )
        machine.screenshot("desktop")
        with subtest("network shares are available, disks are still not mounted"):
            # A guest share served from the VM itself, opened the way Thunar does.
            machine.succeed("mkdir -p /srv/share /tmp/smb && echo hello > /srv/share/file && cp /etc/test-smb.conf /tmp/smb.conf")
            machine.succeed("smbd -D -s /tmp/smb.conf")
            machine.wait_for_open_port(445)
            session = "sudo -u deepwatrcreatur env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus bash -lc "
            machine.succeed(session + "'gio mount -a smb://127.0.0.1/share && gio cat smb://127.0.0.1/share/file' | grep hello")
            assert machine.succeed("lsblk -nro MOUNTPOINTS /dev/vda").strip() == ""

    # GOTCHA: the driver does not stop machines made with create_machine, so a
    # failure would leave QEMU running and the build hanging.
    try:
        check()
        ${lib.optionalString graphical "check_desktop()"}
    except BaseException:
        machine.crash()
        raise

    machine.shutdown()
    assert digest() == before, "the rescue system wrote to the target disk"
  '';
}
