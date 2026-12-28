# quartz and router-backup

quartz is pve-strix rebuilt bare metal: it runs homeserver's services and
Incus. router-backup, the standby VRRP router, is an Incus VM on it.
Why, and the port layout:
[decision 0008](decisions/0008-quartz-router-vm.md). Epic `nch-sny.76`.

Both are clan candidates (`clanCandidate = true`) until installed:
`fleet-deploy` refuses them, Gatus does not ping them, and router-backup is
no VRRP member, so elitedesk stays a lone member.

## Hardware

| Part | Detail |
|---|---|
| Board, CPU | ASUS ROG Strix B450-F, Ryzen 5 3600, 109 GB RAM |
| `PCIEX16_1` | I226-V dual 2.5G. Each port has its own IOMMU group (the card has a PCIe switch). `0a:00.0`, MAC 02:76:c6:01:2a:b0: router-backup's WAN. `09:00.0`, MAC …:af: spare |
| `PCIEX16_2` | GeForce 9500 GS (console; the Ryzen has no iGPU) |
| `PCIEX16_3` (chipset) | 82599ES: port 0 (…:e0:48) LAN to the switch SFP+, port 1 (…:e0:49) unused |
| Onboard | I211 1 Gb, MAC f0:2f:74:cc:be:26 (`04:00.0`): the sync network. Everything on the chipset shares one IOMMU group, so none of it can be passed through |
| Disks | WD SN750 500 GB: system (GRUB, ext4). WD SN580 2 TB: btrfs at `/var/lib/incus-pool`, the Incus pool |

## Networks on quartz

- `br-lan` (82599 port 0) carries quartz's own address, 10.10.11.57 by Kea
  reservation on port 0's MAC, and router-backup's virtio LAN NIC.
- `br-sync` (the onboard I211, since 2026-12-24) carries only router-backup's
  virtio management NIC (192.168.100.100/24) to elitedesk's management
  network (`eno1`, 192.168.100.98). quartz has no address there. The bridge
  has a single physical port and no spanning tree.
- The spare I226 port (`09:00.0`) carried `br-sync` on 2026-12-23. It drops
  its link within milliseconds at 2500 Mb/s with two different cables and
  held only with a `.link` file advertising 1000BASE-T. Both spare ports are
  `Unmanaged`, so cabling one by mistake does not join it to the LAN.
- Incus turns on `br_netfilter`, so bridged frames pass quartz's
  reverse-path filter; `br-sync` is exempt from it, since quartz has no
  route to the sync subnet there and dropped everything router-backup sent.
- `br-sync` is isolated from the LAN by a direct patch cable to `elitedesk`
  `eno1` (1000BASE-T, `192.168.100.98` ↔ `192.168.100.100`) so unauthenticated
  `conntrackd` sync never crosses the LAN.
- The WAN I226 port is `Unmanaged` in networkd. Incus binds it to vfio-pci
  when the VM starts. Keepalived controls WAN activation (`ActivationPolicy=manual`)
  so only the VRRP MASTER raises the shared WAN MAC (`02:76:c6:01:2a:b0`).

## Install (nch-sny.76.5)

With the user present and a console attached.

1. Generate the remaining vars: router-backup's
   `router-healthchecks-ping-url` (a new healthchecks.io check) and quartz's
   `aruba-instant-on-credentials`:
   `nix develop -c clan-admin vars generate router-backup` (and `quartz`).
2. Install quartz with `clan machines install quartz` from the NixOS
   installer. disko wipes both NVMe drives.
3. Create the VM once; the profile comes from the preseed:
   `incus init router-backup --empty --vm --profile router-backup`, attach
   the NixOS installer ISO as a disk with `boot.priority`, start it, and
   check `ls /dev/disk/by-id` against `machines/router-backup/disko.nix`.
4. Install router-backup with `clan machines install router-backup`, then
   generate its `facter.json`.
5. Flip both hosts from `clanCandidate` to `migrated`. router-backup stays
   in `standby` mode (WAN down, no keepalived) until `nch-sny.76.6` switches
   it to `vrrp`. That switch makes elitedesk's next deploy the pairing
   deploy ([router-vrrp.md](router-vrrp.md)).

## homeserver's services (nch-sny.76.7)

On 2026-12-21 homeserver's services moved from the LXC (pve-rog CT 569) to
quartz with their state: Homebridge (same HomeKit bridge, pairings kept),
Semaphore (database and `config.json`, which holds the key that encrypts its
stored secrets), Roundtable (retired 2026-12-24, nch-sny.96), the RustDesk server (`id_ed25519`, so clients
keep trusting it) and Gatus. quartz also answers on the LXC's address,
10.10.11.69, and carries the `homeserver` and `semaphore` names as aliases,
so nothing that uses them needed changing. The `homeserver` inventory entry
is archived, so fleet-status and fleet-deploy skip it; it stays to hold
the address and names for quartz. The LXC was kept stopped for rollback and
deleted on 2026-12-23, along with its machine key, vars and legacy host key.

## Containers from pve-rog (nch-sny.127)

On 2026-12-28, after pve-rog lost power, three of its LXCs moved to Incus
system containers here with their root filesystems, MACs and addresses, so
Kea, DNS, Caddy and `fleet-deploy` needed no change:

| Container | Address | Limits | Was |
|---|---|---|---|
| `apt-cache` (Debian) | 10.10.11.42 | 2 CPUs, 2 GiB | CT 553142 |
| `authentik-host` | 10.10.11.70 | 2 CPUs, 4 GiB | CT 571 |
| `podman` | 10.10.11.84 | 4 CPUs, 16 GiB | CT 570 |

- They are unprivileged, start with quartz (`boot.autostart`) and sit on
  `br-lan`. The two that run Podman need `security.nesting=true`.
- Incus's preseed cannot declare instances, so their settings live only in
  Incus: `incus config show <name>`.
- INVARIANT: the originals stay stopped on pve-rog with `onboot 0` until they
  are deleted. They hold the same MAC and address: never run both. To go
  back, `incus stop <name>` first, then `pct start <id>`; anything written on
  quartz since the move is lost.
- `synology-dsm` stays on pve-rog with its drives, and `scrypted-lxc` for
  pve-rog's iGPU, which quartz has no equivalent of.
- quartz is now a single point of failure for logins (Authentik) as well as
  homeserver's services and the standby router.

GOTCHA: `incus init` reads YAML from stdin and hangs over a non-interactive
SSH; run it with `</dev/null`.

## Updating Homebridge

Homebridge and its web UI come from the NixOS config, pinned newer than
nixos-26.05 by `modules/_packages/homebridge-overlay.nix`. The UI's own
update button cannot replace them: bump the versions and hashes there
instead (set a hash to `lib.fakeHash`, build, and copy the hash Nix
reports). Plugins live in `/var/lib/homebridge/node_modules` and update
from the UI's Plugins page.
