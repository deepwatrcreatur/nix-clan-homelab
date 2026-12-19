# quartz: both NVMe drives. The user confirmed on 2026-12-19 that nothing on
# pve-strix's disks needs keeping (nch-sny.76.2).
# SECURITY: disko formats every disk listed here.
{
  imports = [
    (import ../../modules/_lib/disko-layout.nix {
      device = "/dev/disk/by-id/nvme-WDS500G3X0C-00SJG0_202479800294";
      efi = true;
    })
  ];

  # WHY: Incus storage for router-backup and later guests; btrfs so the pool
  # gets copy-on-write snapshots (Incus's btrfs driver on an existing mount).
  disko.devices.disk.incus = {
    device = "/dev/disk/by-id/nvme-WD_Blue_SN580_2TB_23435E800486";
    type = "disk";
    content = {
      type = "gpt";
      partitions.pool = {
        size = "100%";
        content = {
          type = "btrfs";
          subvolumes."@incus" = {
            mountpoint = "/var/lib/incus-pool";
            mountOptions = [
              "compress=zstd"
              "noatime"
              # WHY: a dead data disk must not stop the host booting.
              "nofail"
            ];
          };
        };
      };
    };
  };
}
