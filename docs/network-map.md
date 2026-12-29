# Network map

The router dashboard's Network page (http://10.10.10.4:8888) draws the
physical network and colours it live. The cables are declared in
`modules/_nixos/router-network-map.nix`; how states are judged is in
nix-router-optimized `docs/router-dashboard.md#network-map`.

**When you move a cable, edit that file.** The map cannot see a move: the old
port just shows as down.

## Where the wiring comes from

Address tables and LLDP of the three switches that answer SNMP (sw-main, the
YuanLey and the HP), read on 2026-12-29, plus the earlier router and quartz
docs. A port that shows many addresses leads to another switch.

| Cable | Evidence |
|---|---|
| YuanLey 8 – sw-main 5, YuanLey 4 – HP A2 | both address tables; LLDP on the HP |
| YuanLey 3 – Dell N1124T-ON Te1/0/3 | address table; LLDP |
| sw-main 4 – SG300 gi5 | address table; LLDP |
| HP 43 – Linksys 25 | address table; LLDP |
| YuanLey 1, 2, 5, 7 – quartz, phoenix, pve-rog, pyrite | address table |
| sw-main 3, 6 – emerald, PowerConnect | address table |

## Confirmed by hand

Some switches answer no SNMP, so the user confirmed these on 2026-12-29:

- elitedesk and the AirPort Extreme are on the Dell N1124T-ON.
- lutron-bridge-2 and the Time Capsule are on the Linksys.

Two small unmanaged switches are left out of the picture on purpose: one
between the Linksys and lutron-bridge-2, and the second box on elitedesk's WAN
leg that `docs/router-election.md` calls a media converter.

A new cable that nobody has checked gets `confirmed = false` and a `note`; the
map then marks it `?`.

## Ports that are not read

The SG300, Linksys, N1124T-ON and PowerConnect do not answer SNMP, so what
hangs from them is judged by ping alone.

`checks.router-network-map` fails when a port on the map belongs to a switch
that Prometheus does not scrape.
