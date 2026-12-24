# Router VRRP Pair

Bead: `nch-sny.36` (VRRP drill). Design background:
[`router-election.md`](router-election.md). How other HA routers solve the
single-WAN-address problem, and why `router-ha` works the way it does:
nix-router-optimized
[`docs/router-ha-prior-art.md`](https://github.com/deepwatrcreatur/nix-router-optimized/blob/main/docs/router-ha-prior-art.md).

`router.mode = "vrrp"` makes a host a member of a VRRP pair. keepalived (via
nix-router-optimized's `router-ha`) decides which member is MASTER: it holds
the gateway 10.10.10.1, raises the WAN with the modem's MAC and DHCP
identity, and runs the services that must exist once. The other member keeps
its WAN down and stays ready to take over without a deploy.

elitedesk is a lone member again since router was retired on 2026-12-09
([Retiring router](#retiring-router)); it was alone from 2026-11-25 (rollout
step 2) until router joined the same day. Rows below marked "only when
paired" are off while it is alone. `checks.router-vrrp` evaluates it in three
layouts (preferred with a peer, backup to a peer, alone) plus its real
inventory entry, so the paired code stays checked for the next member.

The next member is router-backup, an Incus VM on quartz (formerly
pve-strix), with one I226 port passed through for its WAN. It reuses
router's addresses and WAN MAC ([decision
0008](decisions/0008-quartz-router-vm.md), epic `nch-sny.76`).

## What a member gets

| Concern | On a `vrrp` member | Notes |
| --- | --- | --- |
| Gateway 10.10.10.1/16 | keepalived adds it on the MASTER | each member keeps its own `lanAddress` |
| WAN | `router-ha.wan`: `ActivationPolicy=manual`; MASTER sets `takeover.wanMac` and starts DHCP | the network keeps the modem's DUID-EN and IAID; they win over router-ha's derived DUID |
| Dead WAN on the MASTER | `wan.healthCheck`: yields to the peer, pins itself low | only when paired; a lone member keeps the gateway and DNS through an ISP outage |
| Fail-back | waits `vrrpPreemptDelay` (300 s) as BACKUP | |
| Boot | WAN never required for `network-online` | a BACKUP's WAN is down |
| BACKUP's own internet | LAN route via the VIP, metric 2000 | on the MASTER the WAN's DHCP route wins |
| Credentials | all primary ones, plus the shared `router-vrrp-password` | a member becomes MASTER without a deploy |
| Transitions | applied in order through keepalived's notify FIFO | nix-router-optimized #186 (pinned) |
| Connection state | conntrackd syncs flows with the peer over the management NICs (eno1 ↔ ens18, 192.168.100.0/24); the new MASTER commits them before its WAN comes up | `router-ha.conntrackSync`, nix-router-optimized #202; only when paired; `checks.router-vrrp`: "conntrack state syncs over management iff paired". Established connections through NAT survive failover and fail-back |

## Ownership

| Service | Placement | Mechanism |
| --- | --- | --- |
| Kea DHCPv4 | both members, Kea HA **hot-standby** (preferred member primary) | `router-kea.dhcp4.ha`; only when paired |
| Kea D2 | both, updates sent to the VIP (`follow-vip`); a lone member runs it on the MASTER only | `router-kea.ddns.ha.mode` |
| Technitium zones | Secondary of the VIP on every member; the MASTER promotes its copy | `zoneReplication.ha`; only when paired |
| Technitium | both; listens on loopback, the VIP, the node's LAN and management addresses and `::` | replies to D2 come from the VIP |
| Dynamic DNS updates | accepted from loopback, the VIP and both members' LAN addresses, TSIG-signed | `rfc2136.zones.<zone>.updateNetworkACL`; only when paired |
| Static DNS records | written by the zone owner; a Secondary skips them, promotion rewrites them | nix-router-optimized #188 (pinned) |
| inadyn (Cloudflare DDNS) | MASTER | `router-ddns.ha.singleActiveOwner` |
| miniupnpd | MASTER | `router-upnp.ha.singleActiveOwner` |
| IPv6 router advertisements | MASTER is the default router | `routerAdvertisements.mode = "vrrp-owner"` |
| Avahi reflector | MASTER | `singleActiveUnits`; two reflectors would reflect each other |
| Pangolin and gerbil (off, see [below](#pangolin)) | preferred member, while MASTER | `singleActiveUnits`; the database and WireGuard key live there |
| OpenTunnel (off by default) | preferred member while MASTER | The tunnel identity stays on the preferred member. |
| Caddy, iventoy, Tailscale, Suricata, monitoring, SNMP, NTP | both | Caddy and iventoy answer on the VIP; Tailscale runs one subnet router per member |

When the preferred member is not MASTER, Pangolin's public tunnels and PXE
images are unavailable. That is accepted: neither matters during a short
failover.

### OpenTunnel

The [router-tunnels aspect](../modules/aspects/router-tunnels.nix) enables
the client when a route explicitly opts in. No production routes are defined.
An example for an authenticated HTTP webhook on the preferred router is

```nix
services.router-opentunnel.routes.webhook = {
  enable = true;
  port = 9000;
};
```

Enabling this route publishes the local listener through the public relay.
Verify signatures even on loopback requests. Keep administration ports private.
Route names are visible in the Nix store. The client needs no inbound WAN rule.
Set `services.router-opentunnel.hostname` to the assigned hostname only if
dashboard links are wanted.

A manual standby and its promoted specialisation do not enroll. During VRRP
failover the endpoint goes offline until the preferred member returns to
MASTER. For a URL that should survive gateway changes, run the client on
the application host behind the gateway. Test the policy without publishing
anything with `nix build .#checks.x86_64-linux.router-opentunnel`.

### Pangolin

Off since 2026-12-15 (`homelab.pangolin.enable`): it had no resources or
clients. Its database and gerbil's WireGuard key stay in
`/var/lib/pangolin/config` on elitedesk. Before turning it on again, fix its
web interface: nix-router-optimized's `router-pangolin` writes
`.next/.nix_skip_setup`, so an upgrade keeps the old build's `.next` files
and port 3002 never opens.

## Rollout

Each live step needs the operator at both consoles and an agreed window
(docs/plan.md#routers). Record measurements in `nch-sny.36`.

1. **This change**: the mode and its check. No host changes.
2. **elitedesk alone** (`mode = "vrrp"`, no peer): generate
   `router-vrrp-password` (`clan-admin vars generate elitedesk`), then
   `fleet-deploy elitedesk`. Expected: a gateway gap of a few seconds while
   keepalived elects itself (every member starts BACKUP because of
   `preemptDelay`), and a WAN bounce as the MASTER transition reapplies the
   cloned MAC and restarts DHCP with the same identity. Kea keeps running
   alone; zones stay Primary.
   **Done 2026-11-25** (clan #64). Gaps seen from emerald: about 8.5 s for the
   gateway and 7.5 s for DNS on the VIP, while networkd had dropped the old
   static 10.10.10.1 and keepalived waited out its boot delay. Internet was
   lost for about 1.2 s, during the WAN bounce. IPv4 stayed the same, but the
   /56 changed: activation reconfigured the up WAN and networkd's DHCP clients
   sent RELEASE. nix-router-optimized #189 stops that (`SendRelease=no`); take
   it in the pin before any later deploy that touches the WAN.
3. **router into clan** (code): inventory entry with `mode = "vrrp"`,
   priority 100, devices and disks from unified's bare-metal config (igc
   LAN/WAN, e1000e management, Limine), its existing SSH host key imported.
   Read-only hardware checks on router first (`ip -br link`, `lsblk`,
   facter). The gateway address must come from the network, not from the
   `router` host entry, once `router` is a member.
   **Done 2026-11-25** (nch-sny.36.6): `modules/hosts/router.nix`,
   `machines/router/` (NVMe-only disko matching unified's layout, facter),
   `homelab.gateway`. router's fstab and kernel parameters match the running
   system exactly. Its existing ed25519 host key is imported and it has its
   own healthchecks.io check. **From this change on, elitedesk evaluates as
   paired**, so its next deploy is step 4; do not deploy elitedesk for
   anything else in between.
4. **Pair** (live): deploy elitedesk paired (Kea HA waits for its partner,
   then serves alone), then deploy router; its keepalived stays off while it is
   fenced, so run `sudo routerctl ha unfence` once router's services look
   right.
   router's first clan deploy replaces unified's whole configuration, so do
   it with its console at hand. Upload its machine age key first
   (`clan-admin vars upload router`): deploy-rs does not, and sops-nix needs
   it to decrypt the vars. The pin includes nix-router-optimized #189,
   so a WAN reconfigure no longer releases the lease.
   **Done 2026-11-25.** elitedesk's paired deploy kept the /56 and the IPv4
   lease; gaps were about 7.5 s for the gateway and 5 s for internet and DNS,
   and Kea paused DHCP for about 20 s (WAITING, then PARTNER-DOWN) until
   router joined as its hot-standby partner. router's first clan switch
   failed twice and kept running the new generation: an expired shared
   Tailscale key, bare `pangolin`/`gerbil` units (#67), then tailscaled still
   retrying the old key (restart it once after replacing the key). With the
   marker removed, router's keepalived came up BACKUP with no client-visible
   gap.
   Expected: router BACKUP, Kea `hot-standby` on both, zones Secondary on
   router.
5. **Drill**, measuring gateway, IPv4, IPv6, DNS and DHCP gaps from a LAN
   client and the emerald monitors:
   - `systemctl stop keepalived` on the MASTER, then start it (fail-back after
     300 s);
   - pull the MASTER's WAN cable (health check yields);
   - cut the MASTER's power, then boot it (it returns as BACKUP);
   - check the modem kept the IPv4 lease and the /56 at every step.
   **Done 2026-11-25/26** (nch-sny.36.7). The modem kept 99.237.231.178 and
   2607:fea8:a4c5:3600::/56 through every step. Gaps from emerald (1 s
   probes):

   | Step | Gateway | DNS | IPv4 | IPv6 |
   | --- | --- | --- | --- | --- |
   | stop keepalived on MASTER | 0 | 0 | 3.5 s | 3.7 s |
   | fail-back (preempt after 300 s) | 0 | 0 | 0 | 0.3 s |
   | MASTER's WAN cable pulled | | | about 7 s | |
   | MASTER power cut | 3.2 s | 2.2 s | 6.7 s | **90 s, then flapping for 2.5 min** |
   | fail-back after the power cut | 0 | 0 | 0 | 2.8 s |

   Pulling the WAN cable put elitedesk in FAULT with its priority pinned to 1
   for 900 s, as designed. Kea went PARTNER-DOWN on the survivor and back to
   hot-standby when the partner returned; zones were promoted and demoted
   each time.

   **IPv6 after the MASTER dies (fixed).** Each member used to advertise
   itself from its own link-local address. A demotion sends a zero-lifetime
   RA, but a MASTER that loses power cannot, so SLAAC clients kept its route
   (router lifetime 1800 s) while neighbor discovery sat in DELAY.
   nix-router-optimized #193 (clan #81) has the MASTER advertise from
   `fe80::1`, which moves with VRRP; clients keep one route `via fe80::1`.
   Power cut repeated 2026-11-27: gateway 3.2 s, DNS 2.2 s, IPv4 6.7 s,
   **IPv6 7.0 s**; the lease and /56 kept; fail-back 1.3 s IPv4, 1.5 s IPv6.

   **Rebooted member preempting without the 300 s hold (fixed in code,
   not yet drilled).** In the repeat, elitedesk's keepalived started (5 s
   boot timer) 8 s after its LAN carrier came up, heard no adverts for
   3.5 s and became MASTER on the master-down timer, which `preempt_delay`
   does not cover. router heard elitedesk's first advert 14 s after that
   carrier: the switch port was likely not forwarding yet (spanning-tree
   delay). nix-router-optimized #196 holds keepalived's start until it
   captures a VRRP advert for our VRID on the LAN, or `peerWaitSec` passes;
   clan sets 60 s on paired members and 0 on a lone member
   (`checks.router-vrrp`: "keepalived waits for the peer iff paired"). A
   member with a live peer starts as soon as its port forwards. The cost:
   when both routers cold-start together (a house power cut), neither hears
   the other until one gives up, so the gateway comes up to 60 s later than
   before. Making both router ports edge/portfast on the switch still
   shortens every boot. nch-sny.36.11.

   **The real cause: elitedesk never hears VRRP multicast.** Deploying
   #196 on 2026-11-27 showed the gate on elitedesk waiting the full 60 s
   while router sent adverts every second. From a LAN host, UDP multicast,
   protocol-112 broadcast and unicast all reached elitedesk, but no
   protocol-112 multicast did (224.0.0.1, .18, .19), even with the group
   joined: its NIC's `rx_multicast_phy` stayed flat through a 2000-packet
   burst that router received. Something on the LAN drops it on the way
   to elitedesk's port; router hears elitedesk fine, so the drop is
   one-way. A freshly started elitedesk therefore always took over after
   about 3 s, and the pair only looked healthy because router heard the
   higher priority and stepped aside. Spanning tree was not the cause.
   The path from router to elitedesk crossed sw-main (TE6) and two more
   switches. "Unknown multicast: flood" on sw-main did not help; after one
   switch was removed (leaving the Dell N1124T-ON), router's adverts
   reached elitedesk, but test packets from a LAN host still did not.
   Instead of depending on switch settings, VRRP now goes unicast to the
   peer's LAN address (nix-router-optimized `unicastPeers`;
   `checks.router-vrrp`: "VRRP adverts go unicast to each peer's LAN
   address").

   Switching the live pair: a unicast node drops multicast adverts and the
   reverse, so a half-switched pair has two MASTERs. Mask keepalived on
   the BACKUP (`systemctl mask --runtime --now keepalived`), deploy it,
   deploy the MASTER, then unmask and start the BACKUP. Deploy elitedesk
   over its LAN address: this workstation reaches the management address
   only through the gateway, and that path breaks while the VIP moves.
   `fleet-deploy`, `fleet-status` and the deploy-rs nodes now use each
   VRRP member's LAN address (inventory `deployTarget`), so plain
   `fleet-deploy <router>` does this. After an abort to an older
   `primary` generation the node address is gone from the LAN (a primary
   holds only the gateway); deploy the current configuration back with
   `nix develop -c deploy .#elitedesk --hostname 192.168.100.98`.

   Done 2026-11-27 with router as MASTER: the gateway was down 145 s
   (15:14:35-15:17:01). The MASTER's keepalived waited the full
   `peerWaitSec` because the masked BACKUP sent nothing, and
   switch-to-configuration waited with it; deploy-rs's default activation
   timeout cancelled the activation and the rollback restarted keepalived
   through a second 60 s wait. `modules/deploy-rs.nix` now sets
   `activationTimeout = 300`. Afterwards router sent unicast adverts to
   10.10.10.4 and elitedesk's gate heard the first one and started as
   BACKUP.

   Power cut repeated 2026-11-27 16:00 on unicast: router MASTER at
   16:00:57; gateway 2.2 s, IPv6 5.7 s, IPv4 9.4 s. elitedesk's LAN came up
   at 16:02:10, its gate heard router at 16:02:18 and keepalived started as
   BACKUP; it preempted at 16:07:23 (the full 300 s), fail-back 1.3 s IPv4,
   0.3 s IPv6. Lease and /56 kept; clients' route stayed `via fe80::1`.

   The first power-cut attempt (router as MASTER) cost about 10 minutes for
   an unrelated reason: elitedesk's WAN cable had worked loose at its NIC
   after the cable-pull step, so as MASTER it got no DHCP answer. Check WAN
   cabling before a drill. The loose cable also raised elitedesk's WAN
   carrier once while it was BACKUP.

   DHCP DDNS across failover (nch-sny.30.1), 2026-12-01 00:39-00:54, with
   elitedesk MASTER. Test clients ran in network namespaces on emerald
   (busybox `udhcpc`, sending a hostname and FQDN). Their leases came from
   elitedesk's Kea throughout, since Kea HA serves independently of VRRP.
   - `ddns-test-1201` got 10.10.200.114. Its A and PTR records were on the
     VIP at once and on router (zone Secondary) within 15 s, at serial 7464.
   - `systemctl stop keepalived` on elitedesk: router became MASTER, with a
     3.9 s gap for IPv4 and 6.2 s for IPv6, and kept the same public
     address. The record resolved on the new MASTER.
   - `ddns-test-1201b` (10.10.200.116), registered while router was
     MASTER: D2 sent its update to the VIP and router, now zone Primary,
     accepted it.
   - `systemctl start keepalived` on elitedesk: it preempted after 304 s,
     with gaps of 0.4 s for IPv4 and 1.7 s for IPv6. Both names, forward
     and reverse, resolved on the VIP, 10.10.10.4 and 10.10.10.2, all at
     serial 7592.
   - Removing the records failed. busybox's RELEASE never reached Kea, and
     `lease4-del` with `update-ddns` removed the A records only. Technitium
     rejected D2's second removal step, so the PTR and DHCID records stay
     (nix-router-optimized bead `router-l9d`). Every release or expiry
     takes this path.
   - Rebooting router (BACKUP) at 00:51 cost the LAN nothing: the longest
     ping gap was 0.2 s, the probe interval. It booted the waiting
     generation, started as BACKUP and resynced 4301 conntrack entries.
   - Rebooting elitedesk (MASTER) at 00:58: router took over with gaps of
     7.1 s for IPv4 and 6.4 s for IPv6, and the same public address.
     elitedesk was reachable again after 61 s, started as BACKUP and
     preempted at +357 s, with gaps of 0.4 s for IPv4 and 3.3 s for IPv6.
     Both nodes now run their booted generation with no failed units. The
     IPv4 gap was longer than with `systemctl stop keepalived` (3.9 s) or
     the power cut (5.7 s).

## Retiring router

On 2026-12-09 the user retired `router` (the BACKUP, priority 100); its
hardware becomes the macOS host amethyst (bead `nch-m0m`). It was powered off
and fenced (`/var/lib/router-failover/demoted`, linked to
`/var/lib/router-ha/fenced`) first. Its VRRP flapping between 2026-12-07 and
2026-12-09 came from a LAN loop (Dell N1124T-ON to Cisco SG300), not from
this design.

`nch-m0m.1` archives the `router` inventory entry (`archived = true`,
hardware details kept). Every peer-dependent setting comes from the active
`vrrp` members, so elitedesk evaluates as a lone member with no other change:
no unicast peers and no peer wait for keepalived, no WAN health check, no
conntrackd sync, Kea without HA, D2 `single-active`, zones Primary with no
zone HA, DNS update ACLs back to loopback, and no Alertmanager cluster.
Gatus, Prometheus scrapes, `fleet-status`, `fleet-deploy` and the borg
checks no longer list router; `machines/router/` and
`modules/hosts/router.nix` are removed (see git history).

The names `router`, `dns`, `dhcp`, `firewall` and every service alias stay
on the gateway: they now come from `homelab.dns.gateway` in
`modules/dns-zones.nix` rather than from the router host entry, and carry no
SSHFP record. `router-management` is gone. Gatus pings the gateway as its own
endpoint. Cloudflare DDNS labels moved to elitedesk's `ddnsServices`.

Deploy elitedesk with the user present: `nix develop -c fleet-deploy --diff
elitedesk`, then `nix develop -c fleet-deploy elitedesk`. Expect a short
gateway gap while keepalived restarts with its new config, and Kea
restarting without HA. Afterwards check that DHCP leases are granted, that a
DDNS-registered name still resolves on the gateway (the zones become plain
Primary), and that `routerctl ha` shows elitedesk MASTER.

Left for the operator: pause or delete router's healthchecks.io check; the
borg repository `/var/lib/borgbackup/router` on emerald is no longer
configured but still on disk; shared clan vars still list router as a
recipient until they are re-encrypted (router's age key goes with its disk
wipe, nch-m0m.2).

## Abort

At any step: fence router (`sudo routerctl ha fence`), then deploy
elitedesk's previous generation (`mode = "primary"`) with `fleet-deploy` or
its boot menu. elitedesk then holds the gateway statically again, as after
the 2026-11-24 move.

The fence is nix-router-optimized's
([router-ha-pair-guide.md#abort-fence](https://github.com/deepwatrcreatur/nix-router-optimized/blob/main/docs/router-ha-pair-guide.md#abort-fence)).
It writes `/var/lib/router-ha/fenced`, which puts router's running keepalived
in FAULT within a second (no need to stop it) and keeps keepalived from
starting after a reboot. `routerctl ha unfence` lifts it; do that only when
router may compete for the gateway again. `checks.router-vrrp` checks the
unit condition.

Before the upstream fence, the marker was `/var/lib/router-failover/demoted`
(created by hand with `touch`), and older generations still check it.
router-role's activation turns that path into a symlink to
`/var/lib/router-ha/fenced`, after moving an existing marker file there. A
rollback to an older generation is therefore fenced exactly while the new
marker exists, and `routerctl ha unfence` lifts the fence for every
generation (`checks.router-fence-migrate`). In an older generation, `rm` on
the old path removes only the symlink, so the router stays fenced until
`routerctl ha unfence`.

While elitedesk runs that primary generation, its LAN node address
10.10.10.4 is absent, and `fleet-deploy elitedesk` (which targets it while
the inventory says `vrrp`) cannot connect. To return to VRRP, deploy over
the management address: `nix develop -c deploy .#elitedesk --hostname
192.168.100.98`.
