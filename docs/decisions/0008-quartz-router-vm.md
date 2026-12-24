# 0008: quartz runs the services; router-backup runs in an Incus VM on it

Status: **Accepted** (2026-12-19, user decision).
Context: bead `nch-sny.76.1`; epic `nch-sny.76` rebuilds pve-strix as the
bare-metal host quartz, taking over homeserver's services and router's place
as the second VRRP member ([`router-vrrp.md`](../router-vrrp.md)).

## Decision

quartz is two NixOS machines on one box:

- **quartz** (bare metal) runs the `homeserver-services` aspect and Incus.
  It is not a router. It has no WAN interface and holds no router vars.
- **router-backup** is an Incus VM running `router-role` as the second VRRP
  member, with nothing else on it. Its name says its one job: standby router.

| Port | Hardware | Used by |
|---|---|---|
| WAN | I226 dual 2.5G card in `PCIEX16_1`, port with MAC 02:76:c6:01:2a:b0 (`0a:00.0`) | router-backup only (that port passed through with VFIO) |
| LAN | 82599 port 1, 10G to the switch SFP+ | Host bridge: quartz's own LAN address and the VM's virtio LAN NIC |
| VRRP / conntrackd sync | Onboard I211 (MAC f0:2f:74:cc:be:26) to elitedesk's management network (changed from the I226's second port on 2026-12-24, `docs/quartz.md`) | Host bridge with no host address; only the VM's virtio NIC |
| Spare | 82599 port 2, I226 port with MAC 02:76:c6:01:2a:af (`09:00.0`) | quartz host |

- elitedesk stays the preferred router. The VM takes `vrrpPriority = 100`,
  as router had.
- The VM reuses router's identity once router is archived (`nch-m0m.1`):
  `lanAddress` 10.10.10.2/16, `managementAddress` 192.168.100.100/24 and
  `takeover.wanMac` 02:76:c6:01:2a:b0. The modem's lease and IPv6 prefix
  are tied to that MAC.
- homeserver's services listen on quartz's LAN address only, plus Tailscale.
  RustDesk stays LAN and Tailscale only: no WAN port, no Pangolin route.

## Why

- **The internet-facing machine is the isolated one.** If the router is
  compromised, the attacker is root in a VM. They do not reach the host,
  Semaphore's Ansible SSH keys, Roundtable's API keys or the cache
  credentials.
- **The router policy holds without exceptions**
  ([`plan.md#routers`](../plan.md#routers)): routers hold no outbound SSH
  keys and get only the vars they use. The VM gets only router vars. The
  host is not a router, so `homeserver-services`, `nix-cache-auth` and
  `remote-builder-client` stay on it unchanged.
- **Only the I226 can be passed through.** On the B450-F every device behind
  the chipset (USB, SATA, the I211, both 82599 ports, `PCIEX16_3` and the
  x1 slots) shares one IOMMU group. SR-IOV VFs inherit that group. The
  CPU-attached slots have their own groups: the GPU is in `PCIEX16_2`, and
  the I226 went into `PCIEX16_1`. The card has its own PCIe switch, so each
  port sits in a separate group (checked 2026-12-19); the VM takes only the
  WAN port. Each port links at Gen2 x1 (about 4 Gb/s), enough for 2.5G.
- **The added dependency is acceptable because the VM is the backup.** When
  quartz's host or Incus is down, elitedesk routes alone, as it has since
  2026-12-09.
- **WAN from the I226, not the 82599:** the WAN path is capped at 2.5G by
  the link between the WAN switches, so 10G gains nothing. An 82599 WAN
  port could not be passed through, so the host would have to bridge WAN
  frames.

## Rejected

- **Router on the host, services in an Incus guest.** It is simpler, but the
  internet-facing kernel would be root over every guest and its secrets.
- **ACS override to split group 17.** It defeats the isolation that is the
  reason for the VM.
- **One machine with both roles.** That breaks the router policy for
  Roundtable, Aruba, Semaphore, `nix-cache-auth` and `remote-builder-client`.

## Consequences

- `nch-sny.76.4` defines two machines: quartz (host) and router-backup.
- The VM starts at boot. Its keepalived stays fenced until the pairing
  drill (`nch-sny.76.6`): two active members with one WAN MAC would fight
  over the modem's lease.
- Rebooting quartz takes the backup router down with it. elitedesk carries
  the gateway meanwhile.
- On a router host, `networking.firewall` is off and `router-firewall` owns
  the ruleset, so `openFirewall` is silently ignored. That no longer applies
  to the services, which run on the host, not the router.
- homeserver's LXC-only workarounds (`ping_group_range` in
  service-homepage, gatus running as root) are revisited for bare metal in
  `nch-sny.76.4`.
- Search upstream first ([0003](0003-upstream-first.md)): NixOS
  `virtualisation.incus` for the host, and whatever clan-core offers for
  defining and deploying Incus VMs.
