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

## Guesses, marked `?` on the map

- elitedesk and the AirPort Extreme are on the Dell N1124T-ON: the YuanLey
  sees all three through port 3, and the Dell answers no SNMP.
- lutron-bridge-2 and the Time Capsule are on the Linksys: the HP sees them
  through port 43, and the Linksys answers no SNMP. An unmanaged switch in
  between would look the same.
- The WAN media converter still exists. `docs/router-hardware.md` has
  elitedesk's optic going straight to the WAN switch.

Set `confirmed` (drop the `guess` wrapper) once someone has looked.

## Ports that are not read

The SG300, Linksys, N1124T-ON and PowerConnect do not answer SNMP, so what
hangs from them is judged by ping alone.

`checks.router-network-map` fails when a port on the map belongs to a switch
that Prometheus does not scrape.
