# NixOS rescue image

A live system for repairing homelab machines: it boots into RAM, gets an
address over DHCP and lets the operator in over SSH. It boots from a USB stick
or from the LAN ([Network boot](#network-boot)). Epic `nch-sny.72`.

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

## Network boot

`services.rescue-pxe` (`modules/_nixos/rescue-pxe.nix`) serves the images from
the primary router through plain iPXE. **It is off** until an operator turns it
on; [`pxe-audit.md`](pxe-audit.md#decision) says why it replaces iVentoy.

1. The firmware asks for a boot file. Kea's client classes answer UEFI x86_64
   PXE clients with `ipxe.efi` over TFTP, and UEFI HTTP-boot clients with its
   URL. Other clients, BIOS included, get no boot file.
2. iPXE asks again and gets the menu, `http://10.10.10.1/ipxe/menu.ipxe`. It
   boots the local disk after 15 seconds, so a machine set to try the network
   first still starts normally.
3. A rescue entry loads the kernel and an initrd holding the whole system from
   `/rescue/current/<edition>/`. The menu labels `rescue` and
   `rescue-graphical` stay the same across releases.

Network boot needs more RAM than the USB stick: 8 GB for the console edition,
12 GB for the graphical one. iPXE and the kernel each hold a copy of the initrd
while it loads. With less, iPXE reports `Could not boot: Error 0x7f048289` and
returns to the menu; use the USB stick there.

Only the primary router does this: while its standby holds the gateway address,
network boot does not work.

Secure Boot must be off: `ipxe.efi` is not signed. HTTP on the LAN is neither
encrypted nor authenticated, so nothing secret may go into an image.

### Turning it on

Needs the operator's approval, because the first step changes what Kea and
Caddy on the router serve.

1. In `modules/hosts/elitedesk.nix` set `services.rescue-pxe.enable = true;`
   (this turns iVentoy and its boot options off) and deploy elitedesk.
2. Publish a release and activate it:

   ```sh
   release=$(nix build .#rescue-release --no-link --print-out-paths)
   nix copy --to ssh://deepwatrcreatur@elitedesk "$release"
   ssh elitedesk sudo rescue-pxe install "$release"
   ssh elitedesk sudo rescue-pxe activate "$(cat "$release/version")"
   ```

`install` copies the release (about 8 GB) to `/srv/pxe/rescue/<version>` and
checks it against its `SHA256SUMS`; clients do not see it until `activate`,
which checks it again and switches the `current` link.

### Rolling back

- To an earlier release: `sudo rescue-pxe list`, then
  `sudo rescue-pxe activate <version>`. `remove <version>` frees the space.
- Withdraw the images but keep the menu: `sudo rescue-pxe deactivate`.
- Altogether: set `enable = false` and deploy. Clients get no rescue boot file
  from their next request on; files under `/srv/pxe` stay.

### Getting the ISO without network boot

Every release carries both ISOs. From a machine on the LAN:

```sh
base=http://10.10.10.1/rescue/current
curl -O $base/SHA256SUMS
curl --create-dirs -o iso/<name>.iso $base/iso/<name>.iso    # names: $base/iso/
sha256sum --check --ignore-missing SHA256SUMS
```

The manifest comes from the same server, so this catches a damaged download,
not a tampered one. For that, compare with `SHA256SUMS` of a local
`nix build .#rescue-release`.

## What is tested

`nix build .#checks.x86_64-linux.rescue-iso` (and `rescue-graphical-iso`) boots
the ISO in a UEFI VM and logs in over SSH from outside it. It checks sudo, that the system runs from
RAM, and that the VM's disk (ESP, Linux home and swap partitions) is visible
but byte-for-byte unchanged afterwards. The graphical check also opens each
program and an SMB share. Real hardware is `nch-sny.72.5`.

`checks.rescue-pxe` boots a diskless UEFI VM from a second VM running Kea,
TFTP and HTTP from the module above, picks each edition in the menu and logs in
over SSH. It also checks that `rescue-pxe` refuses damaged releases and rolls
back. UEFI HTTP boot is configured but not covered: the VM firmware only does
PXE.
