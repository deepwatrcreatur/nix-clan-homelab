# NixOS rescue image

A live system for repairing homelab machines: it boots into RAM, gets an
address over DHCP and lets the operator in over SSH. Epic `nch-sny.72`; booting
it from the LAN's PXE menu is `nch-sny.72.4`.

```sh
nix build .#rescue-iso          # result/iso/nixos-rescue-<release>-x86_64-linux.iso
```

Write it to a USB stick with `dd` and boot it under UEFI. The image is
copied to RAM, so the stick can be removed once it is up. Allow about 4 GB of
RAM.

## Access

- `ssh deepwatrcreatur@<address>` with any operator key in `keys/`. The host is
  called `rescue`; `ip -br a` on the console shows its address.
- `sudo` needs no password. Root cannot log in over SSH.
- No account has a password. The console logs in by itself, so whoever is at
  the machine has full control of it.
- sshd makes a new host key at every boot, so expect an unknown or changed
  host key. Compare it with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`
  on the console, and connect with
  `-o UserKnownHostsFile=/dev/null` to avoid saving it.

## Disks

Nothing on the machine's disks is mounted, assembled or written automatically:
partition auto-discovery, md assembly and LVM activation are all off. Do it by
hand, read-only first:

```sh
lsblk -f
sudo mount -o ro /dev/nvme0n1p1 /mnt
sudo mdadm --assemble --scan --readonly
sudo vgchange -ay
sudo apfs-fuse /dev/sda2 /mnt                       # APFS is read-only
sudo mount -t cifs //synology/<share> /mnt -o user=<user>
```

Imaging and checks: `ddrescue`, `partclone`, `b3sum`, `smartctl`, `nvme`,
`efibootmgr`, `sgdisk`, `testdisk`.

## What is tested

`nix build .#checks.x86_64-linux.rescue-iso` boots the ISO in a UEFI VM and
logs in over SSH from outside it. It checks sudo, that the system runs from
RAM, and that the VM's disk (ESP, Linux home and swap partitions) is visible
but byte-for-byte unchanged afterwards. Real hardware is `nch-sny.72.5`.
