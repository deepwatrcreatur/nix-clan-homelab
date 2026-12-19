# router-backup: the Incus VM's root disk.
# GOTCHA: Incus exposes the root volume as a virtio-scsi disk with this id;
# confirm with `ls /dev/disk/by-id` in the installer (nch-sny.76.5).
import ../../modules/_lib/disko-layout.nix {
  device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_incus_root";
  efi = true;
}
