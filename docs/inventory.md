# Host inventory

`inventory/hosts.nix` is the source for homelab host identity, connectivity,
classification, and per-host router hardware. `modules/inventory.nix` adds
derived identity and deployment fields; `inventory-matches-unified` checks
the legacy overlap while Unified remains authoritative for unmigrated systems.

| Field | Source | Readers |
| --- | --- | --- |
| Inventory key | Attribute name in `inventory/hosts.nix` | `homelab.hosts`, den host composition, Clan machine names, deploy outputs |
| `kind`, `system` | `inventory/hosts.nix` | den host definitions, Clan machine platform, inventory parity check |
| `addresses.ip`, `addresses.hostname`, `addresses.sshHostname` | `inventory/hosts.nix` | Read-only `sshTarget`, router role, user SSH config, Clan and deploy targets |
| `sshTarget` | Derived from `addresses.sshHostname`, then `addresses.hostname`, then `addresses.ip` | Clan target, deploy-rs target, fleet deploy and status, user SSH config |
| `inventoryName`, `fqdn`, `sshHostKeyAlias` | Derived from inventory key and `homelab.domain` | Clan target, deploy-rs, fleet deploy/status, managed SSH config |
| `sshUser` | `inventory/hosts.nix` (default `deepwatrcreatur`) | Clan target, fleet deploy/status, managed SSH config, parity check |
| `aliases` | `inventory/hosts.nix` | Managed SSH config, cache alias validation, parity check |
| `sshAliases` | `inventory/hosts.nix` (default `[ ]`) | Managed SSH config only, no DNS record: for a name DNS gives to something else, such as `synology` (the router's Caddy, for DSM's web UI) |
| `cacheAliases` | `inventory/hosts.nix` | Builder/cache host parity with Unified |
| `description` | `inventory/hosts.nix` | Inventory parity with Unified |
| `roles` | `inventory/hosts.nix` | Clan tags, den role composition, deployment backend derivation, router-class and builder grouping checks |
| `deployBackend` | Derived from `roles` (`router` uses deploy-rs; other roles use Clan) | `fleet-deploy` dispatch |
| `router` | `inventory/hosts.nix` | Router-role composition, topology, router validation checks |
| `router.ddnsServices` | `inventory/hosts.nix` | Cloudflare DDNS labels in the router role; parity check against Unified |
| `dhcpReservation` | `inventory/hosts.nix` | Kea reservation generation; parity check against Unified |
| `homelab.networks` | `inventory/networks.nix` | Router LAN, management, and overlay VPN subnets (`trusted` feeds `homelab.trustedRemoteIps` for Caddy's `@trusted` matcher; disjointness verified by `checks.inventory-networks`) |
| `includeSsh` | `inventory/hosts.nix` | Managed user SSH config and known-host generation, parity check |
| `sshOptions` | `inventory/hosts.nix` (default `{ }`) | Managed user SSH config: extra `ssh_config` options for that host; a non-empty set adds the host even with `includeSsh = false` ([SSH options](#ssh-options)) |
| `managementUrl` | `inventory/hosts.nix` (default `null`) | Homepage Networking section |
| `archived` | `inventory/hosts.nix` | Active inventory and deployment filtering |
| `clanCandidate`, `migrated` | `inventory/hosts.nix` | Offline candidate checks, Clan composition and deployment gating |

| `homelab.dns.zones` | Synthesized from `homelab.hosts`, `homelab.dns.serviceAliases`, and `homelab.dns.externalAliases` (`modules/dns-zones.nix`) | Router Technitium `services.router.dnsZones`, `packages.dns-zone-file`, `checks.dns-zone-synthesis` |
| `packages.dns-zone-file`, `packages.dns-sshfp-records` | Synthesized from `homelab.hosts` and committed host SSH public keys (`vars/per-machine/*/openssh/`, `keys/`) | RFC 1035 Technitium zone export and RFC 4255/6594 `SSHFP` records |

`includeDns` was removed: every non-archived host with `addresses.ip` is
synthesized directly into `homelab.dns.zones` (`modules/dns-zones.nix`) for
Technitium DNS, and DHCP reservations use each host's explicit
`dhcpReservation` plus `addresses.ip`.

The router aspect now reads DHCP reservations, Technitium static DNS zones,
Cloudflare DDNS labels, and subnet facts from NCH inventory.
`inventory-matches-unified` checks the overlapping reservation and DDNS values
until their migration bead is closed.

## SSH options

Devices outside the fleet, such as the managed switches, get an entry in
emerald's SSH config by setting `sshOptions` in their inventory record. The
record also carries the device's `sshUser`. Keep device-specific workarounds
there, not in `modules/_hm/emerald-shell/ssh.nix`.

The switches run old SSH servers that current OpenSSH refuses by default.
Each record enables only the legacy algorithm that switch offers:

| Host | Login user | Extra option |
| --- | --- | --- |
| `sw-cisco-sg300-52p` | your SG300 account (`ssh <user>@sw-cisco-sg300-52p`) | `KexAlgorithms +diffie-hellman-group-exchange-sha1` |
| `sw-hp-2910al-48g-poe` | `admin` | `KexAlgorithms +diffie-hellman-group14-sha1` |
| `sw-yuanley-ys100-0008ms` | `admin` | `ssh-rsa` host keys only |

All three also set `HostKeyAlgorithms +ssh-rsa`, `PubkeyAcceptedAlgorithms
+ssh-rsa` and `ControlMaster no`. The last one stops a stale master
connection from outliving a switch reboot.

These switches accept RSA user keys only, so they use a dedicated key,
`~/.ssh/id_rsa_switches`. If that file is missing, password login still
works. To set the key up on a fresh workstation:

```sh
ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_rsa_switches
ssh-keygen -e -f ~/.ssh/id_rsa_switches.pub   # SSH2 (RFC 4716) form for the switch UIs
```

Paste the SSH2 form, including the `BEGIN`/`END` lines, into the switch's user
key page. On the SG300 that is Security > SSH Server > SSH User
Authentication. The switches' host keys are not pinned; the first connection
asks to trust them.
