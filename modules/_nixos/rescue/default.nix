# NixOS rescue image: boots into RAM, takes DHCP on every wired link, and lets
# the operator in over SSH with sudo. It must never touch the disks of the
# machine it runs on unless asked to. See docs/rescue.md.
{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  # WHY: not installation-cd-minimal.nix: its installation-device.nix adds a
  # `nixos` user and root with empty passwords, plus a copy of nixpkgs.
  imports = [
    "${modulesPath}/installer/cd-dvd/iso-image.nix"
    "${modulesPath}/profiles/base.nix"
  ];

  isoImage = {
    makeEfiBootable = true;
    makeUsbBootable = true;
    edition = lib.mkDefault "rescue";
  };
  image.baseName = lib.mkForce "nixos-${config.isoImage.edition}-${config.system.nixos.release}-x86_64-linux";
  hardware.enableAllHardware = true;
  hardware.enableRedistributableFirmware = true;

  boot.kernelParams = [
    # WHY: the USB stick can be pulled and the target's disks stay free.
    "copytoram"
    # INVARIANT: no disk is mounted, assembled or written automatically. This
    # stops systemd from mounting ESP, home and swap partitions it discovers.
    "systemd.gpt_auto=0"
  ];
  # INVARIANT: see above; md arrays and LVM volumes are assembled by hand
  # (`mdadm --assemble --scan --readonly`, `vgchange -ay`).
  boot.swraid.enable = lib.mkForce false;
  services.lvm.enable = false;
  boot.zfs.forceImportRoot = false;
  swapDevices = lib.mkForce [ ];
  # WHY: systemd-pstore would move the target's crash logs out of EFI storage.
  systemd.services.systemd-pstore.enable = false;

  networking = {
    hostName = "rescue";
    useNetworkd = true;
    useDHCP = false;
  };
  systemd.network = {
    networks."10-wired" = {
      matchConfig = {
        Type = "ether";
        Kind = "!*";
      };
      networkConfig.DHCP = "yes";
      # WHY: a board with unplugged ports must still count as online.
      linkConfig.RequiredForOnline = "routable";
    };
    wait-online.anyInterface = true;
  };

  users.mutableUsers = false;
  users.users.deepwatrcreatur = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keyFiles = [
      ../../../keys/deepwatrcreatur-stable.pub
      ../../../keys/deepwatrcreatur-phoenix.pub
      ../../../keys/deepwatrcreatur-pyrite.pub
      ../../../keys/deepwatrcreatur-amethyst.pub
    ];
  };
  security.sudo.wheelNeedsPassword = false;
  # WHY: no account has a password; whoever is at the console owns the machine.
  services.getty.autologinUser = "deepwatrcreatur";
  services.getty.helpLine = "Rescue system: disks are not mounted. `lsblk -f` lists them, `ip -br a` shows the address.";

  # SECURITY: the image ships no host key; sshd generates one at each boot.
  services.openssh = {
    enable = true;
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # On top of nixpkgs' profiles/base.nix (testdisk, gptfdisk, parted,
  # efibootmgr, ddrescue, cryptsetup, smartmontools, nvme-cli, tcpdump, ...).
  environment.systemPackages = with pkgs; [
    # Filesystems and disks
    apfs-fuse
    apfsprogs
    dosfstools
    mtools
    btrfs-progs
    lvm2.bin
    mdadm
    partclone
    # Imaging and checksums
    pv
    zstd
    b3sum
    rsync
    # Network and shares
    cifs-utils
    samba
    nfs-utils
    ethtool
    iperf3
    mtr
    nmap
    curl
    # Inspection and shell
    dmidecode
    lshw
    lsof
    htop
    tmux
    git
    ripgrep
  ];

  system.stateVersion = config.system.nixos.release;
}
