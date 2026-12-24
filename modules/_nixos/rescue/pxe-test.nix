# Boots a diskless UEFI machine from the network: firmware PXE, Kea's client
# classes, iPXE over TFTP, the menu and a published release over HTTP.
{
  lib,
  pkgs,
  nixpkgs,
  mkRelease,
}:
let
  sshKeys = import "${nixpkgs}/nixos/tests/ssh-keys.nix" pkgs;
  qemu = (import "${nixpkgs}/nixos/lib/qemu-common.nix" { inherit (pkgs) lib stdenv; }).qemuBinary pkgs.qemu_test;
  release = mkRelease {
    modules = [
      {
        users.users.deepwatrcreatur.openssh.authorizedKeys.keys = [ sshKeys.snakeOilEd25519PublicKey ];
        boot.kernelParams = [ "console=ttyS0" ];
      }
    ];
    # WHY: speed; compression does not matter here.
    isoModules = [ { isoImage.squashfsCompression = "zstd -Xcompression-level 1"; } ];
    netbootModules = [ { netboot.squashfsCompression = "zstd -Xcompression-level 6"; } ];
  };
  # Like the gateway: an address next to the router's own, which TFTP must
  # answer from.
  vip = "10.10.10.1";
  # The RAM each edition needs according to the menu.
  clientCommand = memory: lib.concatStringsSep " " [
    qemu
    "-m ${toString memory} -smp 2"
    "-netdev vde,id=lan,sock=$QEMU_VDE_SOCKET_1"
    "-device virtio-net-pci,netdev=lan,mac=52:54:00:00:00:99,romfile="
    "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}"
    "-drive if=pflash,format=raw,unit=1,file=vars.fd"
  ];
in
pkgs.testers.runNixOSTest {
  name = "rescue-pxe";
  globalTimeout = 1500;

  nodes.router =
    { pkgs, ... }:
    {
      imports = [ ../rescue-pxe.nix ];
      virtualisation = {
        vlans = [ 1 ];
        memorySize = 2048;
        # The release is copied to /srv/pxe twice.
        diskSize = 24576;
        additionalPaths = [ release ];
      };
      networking = {
        useNetworkd = true;
        useDHCP = false;
        firewall.enable = false;
      };
      systemd.network.networks."10-lan" = {
        matchConfig.Name = "eth1";
        address = [
          "10.10.10.4/24"
          "${vip}/24"
        ];
      };
      services.kea.dhcp4 = {
        enable = true;
        settings = {
          interfaces-config.interfaces = [ "eth1" ];
          lease-database = {
            type = "memfile";
            persist = true;
            name = "/var/lib/kea/dhcp4.leases";
          };
          subnet4 = [
            {
              id = 1;
              subnet = "10.10.10.0/24";
              pools = [ { pool = "10.10.10.100 - 10.10.10.120"; } ];
            }
          ];
        };
      };
      services.rescue-pxe = {
        enable = true;
        address = vip;
        # The script chooses; nothing may boot on its own meanwhile.
        timeoutSec = 600;
      };
      environment.systemPackages = [ pkgs.openssh ];
    };

  testScript = ''
    import os
    import pathlib
    import shutil
    import time

    version = "${release.version}"

    router.start()
    router.wait_for_unit("multi-user.target")
    router.wait_for_unit("kea-dhcp4-server.service")
    router.wait_for_unit("rescue-pxe-tftp.service")
    router.wait_for_open_port(80)
    router.succeed("install -m 600 ${sshKeys.snakeOilEd25519PrivateKey} /root/id")

    with subtest("a damaged release is refused"):
        router.succeed("mkdir -p /tmp/bad && cp -rL --no-preserve=mode ${release}/version ${release}/SHA256SUMS /tmp/bad/")
        router.fail("rescue-pxe install /tmp/bad")
        assert router.succeed("ls -A /srv/pxe/rescue").strip() == ""

    with subtest("install, activate, roll back"):
        router.succeed("rescue-pxe install ${release}")
        router.fail("curl -sf http://${vip}/rescue/current/version")
        router.succeed(f"rescue-pxe activate {version}")
        assert router.succeed("curl -sf http://${vip}/rescue/current/version").strip() == version
        router.fail(f"rescue-pxe remove {version}")
        router.fail("rescue-pxe activate ../../etc")
        router.succeed("mkdir /srv/pxe/rescue/older && cd /srv/pxe/rescue/older && echo older > version && sha256sum version > SHA256SUMS")
        router.succeed("rescue-pxe activate older")
        assert "* older" in router.succeed("rescue-pxe list")
        router.succeed("echo tampered > /srv/pxe/rescue/older/version")
        router.succeed(f"rescue-pxe activate {version}")
        router.fail("rescue-pxe activate older")
        assert f"* {version}" in router.succeed("rescue-pxe list")

    ssh = "ssh -F none -i /root/id -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null deepwatrcreatur@"
    # The firmware's lease has its own client ID, so take the MAC's latest.
    last_lease = "$(grep 52:54:00:00:00:99 /var/lib/kea/dhcp4.leases | tail -1 | cut -d, -f1) "
    ssh += last_lease

    def boot(edition, presses, command):
        client = create_machine(command, name=edition.replace("-", "_"))
        os.makedirs(client.state_dir, exist_ok=True)
        shutil.copyfile("${pkgs.OVMF.variables}", pathlib.Path(client.state_dir) / "vars.fd")
        client.start()
        # GOTCHA: the driver does not stop machines made with create_machine.
        try:
            # GOTCHA: the driver matches whole lines, and the drawn menu never
            # ends one; this is the last line before it.
            client.wait_for_console_text(r"menu\.ipxe : \d+ bytes", timeout=180)
            time.sleep(3)
            for _ in range(presses):
                client.send_key("down")
            client.send_key("ret")
            router.wait_until_succeeds(ssh + "true", timeout=400)
            assert router.succeed(ssh + "cat /etc/rescue-edition") == edition
            router.succeed(ssh + "sudo -n true")
            router.succeed(ssh + "test -d /sys/firmware/efi")
            if edition == "rescue-graphical":
                router.wait_until_succeeds(ssh + "pgrep waybar", timeout=60)
        finally:
            client.crash()

    # The menu lists the local disk first, then the editions.
    with subtest("console edition boots from the network"):
        boot("rescue", 1, """${clientCommand 8192}""")
    with subtest("graphical edition boots from the network"):
        boot("rescue-graphical", 2, """${clientCommand 12288}""")
  '';
}
