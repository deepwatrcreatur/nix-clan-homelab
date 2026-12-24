# NixOS rescue image

A live system for repairing homelab machines: it boots into RAM, gets an
address over DHCP and lets the operator in over SSH. Epic `nch-sny.72`; booting
it from the LAN's PXE menu is `nch-sny.72.4`.

| Edition | Build | ISO | RAM |
| --- | --- | --- | --- |
| Console | `nix build .#rescue-iso` | 1.5 GB | 4 GB |
| Graphical | `nix build .#rescue-graphical-iso` | 2.8 GB | 6 GB, better 8 |

The ISO is in `result/iso/`. The RAM figures are what the VM checks use. Take
the console edition on machines with less memory; both have the same tools.

Write it to a USB stick with `dd` and boot it under UEFI. The image is
copied to RAM, so the stick can be removed once it is up.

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

## Graphical edition

Logs in to Sway by itself. The top bar opens a terminal, Thunar (files), GNOME
Disks and Firefox; Super+Enter and Super+d open a terminal and a program menu.
In Thunar, type `smb://synology-dsm/<share>` into the location bar for a network
share. Clicking a disk volume in Thunar or GNOME Disks mounts it **read-write**;
to look without writing, mount it by hand as above.

It shares `modules/_nixos/sway-session.nix` with the `desktop-sway` aspect.
Sway was chosen over Plasma for size: 5.6 GiB unpacked against 8.9 GiB with the
same browser and disk viewer (the console edition is 2.4 GiB).

## What is tested

`nix build .#checks.x86_64-linux.rescue-iso` (and `rescue-graphical-iso`) boots
the ISO in a UEFI VM and logs in over SSH from outside it. It checks sudo, that the system runs from
RAM, and that the VM's disk (ESP, Linux home and swap partitions) is visible
but byte-for-byte unchanged afterwards. The graphical check also opens each
program and an SMB share. Real hardware is `nch-sny.72.5`.
