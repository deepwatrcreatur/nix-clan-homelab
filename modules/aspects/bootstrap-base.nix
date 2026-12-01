# WHY: Minimal first-stage QEMU/VM bootstrap aspect for router-class installs,
# ported from unified's bootstrap-base + modules/nixos/bootstrap/base.nix.
{ inputs, ... }:
{
  den.aspects.bootstrap-base.nixos =
    {
      lib,
      modulesPath,
      pkgs,
      ...
    }:
    {
      imports = [
        inputs.clan-core.inputs.disko.nixosModules.disko
        "${modulesPath}/profiles/qemu-guest.nix"
      ];

      disko.devices.disk.main = {
        type = "disk";
        device = lib.mkDefault "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi0";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              name = "ESP";
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [
                  "fmask=0077"
                  "dmask=0077"
                ];
              };
            };
            root = {
              size = "100%";
              content = {
                type = "btrfs";
                extraArgs = [ "-f" ];
                subvolumes = {
                  "@" = {
                    mountpoint = "/";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                  "@home" = {
                    mountpoint = "/home";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                  "@snapshots" = {
                    mountpoint = "/.snapshots";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                };
              };
            };
          };
        };
      };

      boot = {
        growPartition = true;
        initrd.availableKernelModules = [
          "uhci_hcd"
          "ehci_pci"
          "ahci"
          "virtio_pci"
          "virtio_scsi"
          "sd_mod"
          "sr_mod"
        ];
        loader = {
          systemd-boot.enable = lib.mkForce false;
          limine.enable = true;
          efi.canTouchEfiVariables = false;
        };
        kernelParams = [ "console=ttyS0,115200" ];
      };

      systemd.services."serial-getty@ttyS0".enable = true;

      networking = {
        useDHCP = lib.mkDefault true;
        networkmanager.enable = true;
        firewall.enable = false;
      };

      services = {
        qemuGuest.enable = true;
        fstrim.enable = true;
      };

      programs.ssh.startAgent = false;

      environment.systemPackages = with pkgs; [
        attic-client
        bashInteractive
        btrfs-progs
        curl
        git
        just
        snapper
        tmux
      ];

      users.users.deepwatrcreatur.extraGroups = [
        "networkmanager"
        "snapper"
      ];
    };
}
