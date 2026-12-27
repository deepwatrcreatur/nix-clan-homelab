# PXE audit: iVentoy and Kea on elitedesk (nch-sny.72.1)

Read-only audit, 2026-12-24, for the NixOS rescue epic (nch-sny.72). Sources:
this repo at `origin/main`, nix-router-optimized `router-kea.nix`, unified's
`docs/router-pxe-boot-architecture.md` and `docs/router-iventoy-evaluation.md`,
iVentoy's documentation, and elitedesk's live state (journal, `ss`, nftables,
iVentoy's log). Nothing on the host was changed.

## Summary

- **PXE does not work today.** iVentoy's web UI runs, but its PXE service
  (TFTP 69, HTTP 16000) has failed at every start since elitedesk took over
  on 2026-11-24: 11 starts, 11 times
  `[HTTP] 0.0.0.0 finally not exist in local ip list, start fail`.
  `systemctl is-active iventoy` still reports `active`, so nothing alerts.
  Kea meanwhile tells every client to fetch `iventoy_loader_16000` from
  10.10.10.1 over TFTP, which nothing serves.
- **Decision: boot the NixOS rescue system through plain iPXE over HTTP, not
  iVentoy.** Keep iVentoy, at most, as an optional "ISO menu" entry that iPXE
  chains to. Reasons are under [Decision](#decision).

## Current ownership

| Piece | Owner | Where |
| --- | --- | --- |
| DHCPv4 for the LAN, PXE options | Kea on the VRRP MASTER (elitedesk today; router-backup is joining as the peer, nch-sny.76.6) | `services.router-kea.dhcp4.pxe`, set in `modules/_nixos/router-primary-edge.nix` |
| Boot server | iVentoy 1.0.26 (free) in External mode | `modules/_nixos/iventoy.nix`, `modules/_packages/iventoy-free.nix` |
| HTTP file server | Caddy, `http://10.10.10.1` with root `/srv/pxe` and `file_server browse` | `router-primary-edge.nix` |
| Storage | `/srv/pxe`, a dedicated 441 GB ext4 disk on elitedesk (`nofail`); `images/` (iVentoy ISOs) and `ipxe/`, both empty | `modules/hosts/elitedesk.nix`, `setup-router-pxe-storage` |
| Placement | Only `routerRole.full` (the inventory primary). router-backup never runs iVentoy, Caddy's PXE site or the PXE options | `router-primary-edge.nix` INVARIANT; `docs/router-vrrp.md` accepts PXE being down during failover |

### What Kea sends

From the evaluated elitedesk configuration:

- `next-server` 10.10.10.1 (the VIP)
- option 66 `tftp-server-name` `router.deepwatercreature.com`
- option 67 `boot-file-name` `iventoy_loader_16000`

These go to every client on the subnet, with no client classes. In External
mode iVentoy is meant to watch the DHCP exchange on the same LAN, notice
BIOS or UEFI, and answer the single virtual name with the right loader over
TFTP. Different-VLAN clients would need per-architecture names (option 93),
which Kea does not send. Clients that are not PXE-booting ignore these
options.

### Transport and UEFI x86_64

- Stage one is TFTP from 10.10.10.1, which is iVentoy's job (port 69). With
  iVentoy's PXE service down, UEFI x86_64 clients time out on TFTP and fall
  through to the next boot entry.
- iVentoy also offers UEFI HTTP boot (`http://<ip>:16000/hboot/loader/uefi/iventoy_loader.efi`)
  and, since 1.0.40, Secure Boot in Standard or ByPass mode. ByPass needs a
  key enrolled on first boot. Our package is 1.0.26, which has no Secure Boot.
  Upstream is now at 1.0.53.
- Pyrite (ASUS PRIME Z590-A, Intel I225-V onboard, Mellanox ConnectX-4 Lx)
  is a standard UEFI x86_64 PXE client. It is not an Apple NetBoot client.

### Why iVentoy's PXE service fails

iVentoy needs a "server IP", which is picked in its web UI and stored in the
binary `/var/lib/iventoy/data/config.dat`. That file holds `0.0.0.0`. iVentoy
waits about two minutes for that address to appear among the host's
addresses, then gives up. The rest of the process keeps running, so systemd
sees a healthy unit. The setting is not declarative: no option, environment
variable or documented API sets it, and `iventoy.sh -R` only reuses the last
configuration saved through the web UI. Setting the IP by hand would bring
the service up on elitedesk. The setting would sit outside this repo, though,
and would have to be the node address (10.10.10.4) or the VIP (10.10.10.1).
The VIP leaves the host on failover.

### LAN access boundaries

- nftables `LAN_LOCAL` and `MGMT_LOCAL` accept TCP 80, 16000 and 26000 and
  UDP 69 and 4011 from the whole LAN (10.10.0.0/16) and the management
  network. `WAN_LOCAL` accepts none of them except Caddy's 80/443.
  `services.iventoy.openFirewall` is `false`; router-firewall's trusted
  ports open these ports instead.
- **SECURITY:** iVentoy's web UI (26000) has no authentication and can start
  or stop the PXE service and change its settings. Any LAN or management
  host can reach it. Caddy has no route to it.
- iVentoy logs `NBD port:10809`, and the firewall does not open 10809. If
  iVentoy uses NBD for some ISO types, those would fail even after the server
  IP is fixed. Check this if iVentoy is kept.
- `http://10.10.10.1` lists `/srv/pxe` to the whole LAN (`file_server browse`).
  That is acceptable for public images. Never put keys or other secrets in a
  rescue image or its initrd.

### Rollback

Nothing is live to roll back today. For the work that follows:

- **DHCP side:** set `services.router-kea.dhcp4.pxe.enable = false` (or revert
  the filename) and deploy elitedesk. Clients stop being offered network boot
  at their next lease. Non-PXE clients are never affected.
- **Artifacts:** files under `/srv/pxe` are plain files served by Caddy. Put
  each publication in its own versioned directory and switch a
  `current` symlink or the iPXE script, so rollback means pointing it back.
- **iVentoy:** `services.iventoy.enable = false` removes the service. Its state
  in `/var/lib/iventoy` is disposable.

## Decision

iVentoy should not boot the NixOS rescue image, for four reasons:

1. **It doesn't run.** Making it run requires a hand-set IP in a binary state
   file, which breaks the repo's declarative and rollback model. That IP also
   ties iVentoy to one node.
2. **ISO booting is the wrong shape.** The epic asks for a RAM-backed system.
   NixOS builds one natively: `system.build.netbootRamdisk` (kernel plus an
   initrd that carries the squashfs) and `system.build.netbootIpxeScript`.
   iVentoy boots ISOs by mapping them over the network and injecting its own
   driver. NixOS is not on any compatibility list we could check (iVentoy's
   list did not load). The NixOS ISO finds its root by label, which only works
   if iVentoy's injection supports NixOS.
3. **It is opaque.** It is closed source and the free edition limits clients.
   unified's evaluation already recommended against making it the first PXE
   path (`router-iventoy-evaluation.md`).
4. **The plain path is almost in place.** Kea already models next-server and
   the boot filename. Caddy already serves `/srv/pxe` over HTTP, and an
   empty `/srv/pxe/ipxe` is waiting.

The prototype belongs in nch-sny.72.4, which must test the menu and UEFI boot
offline anyway. Shape for that bead:

- **Stage one, UEFI only:** Kea gives HTTP-boot clients (vendor class
  `HTTPClient`) a URL such as `http://10.10.10.1/ipxe/ipxe.efi`, with option 60
  set to `HTTPClient`. Classic PXE clients get `ipxe.efi` over TFTP. That needs
  a TFTP server on 69 in place of iVentoy, for example
  `services.atftpd` with root `/srv/pxe/ipxe`. (Built with dnsmasq instead:
  atftpd answers from the router's own address, not the VRRP one, and the
  firmware drops that. See `modules/_nixos/rescue-pxe.nix`.) Clients that are already running
  iPXE (user class `iPXE`) get the menu script URL instead, so the chain stops.
  This needs client classes in nix-router-optimized's `router-kea` PXE options:
  today it emits one filename for everyone.
- **Stage two:** an iPXE menu script at `http://10.10.10.1/ipxe/menu.ipxe`
  with versioned entries pointing at the rescue image's kernel and initrd
  (`netbootIpxeScript` output). It can also offer a "chain to iVentoy" entry
  if iVentoy is ever repaired.
- **Test:** an offline NixOS VM test with UEFI firmware (OVMF), Kea and Caddy
  from the real modules, and a client that boots over the test network.

## Follow-ups

- iVentoy's PXE service never starts on elitedesk, yet the unit reports
  healthy, and Kea advertises a loader nobody serves. Until nch-sny.72.4
  replaces it, either disable the PXE options and iVentoy, or set its server
  IP by hand and add a health check. This decision belongs to the operator
  (filed as its own bead).
- If iVentoy is kept: move to 1.0.53 (Secure Boot), restrict 26000 to an
  admin source, and decide about NBD 10809.

## Fixed in nch-sny.72.6

Making iVentoy run turned up three more blockers beyond the server IP:

- **The saved DHCP mode was Internal.** Had the PXE service ever started,
  iVentoy would have served DHCP on the LAN next to Kea.
- **iVentoy will not start PXE without an image** (`start_server` answers
  `noimg`), and `/srv/pxe/images` was empty.
- **External mode cannot share a host with Kea.** It binds UDP 67 to watch
  DHCP (`dhcp_inuse`).

What the module (`modules/_nixos/iventoy.nix`) does now:

- Runs 1.0.53 and refreshes the packaged files at every start.
- Drops auto-run. After each start, `iventoy-configure` sets ExternalNet
  mode and starts PXE on `serverAddress` through the local API, then waits
  for `running`. If any step fails, the unit fails.
- Copies `services.iventoy.images` into the image directory. elitedesk
  carries the netboot.xyz ISO.
- Exports `keaClientClasses`. In ExternalNet mode Kea names the loader per
  architecture: `bios/iventoy_loader.bin`, `uefi/iventoy_loader.efi`, or
  the HTTP-boot URL. The subnet sends no boot file, since Kea would prefer
  it over a class's.

On elitedesk, PXE now runs from the node address (10.10.10.4). It no longer
depends on holding the VIP, and next-server and option 66 match. The web UI
(26000) is no longer a LAN port. It is served as `iventoy.<domain>` through
Caddy with Authentik forward auth. NBD (10809) is open to the LAN.
`checks.iventoy` PXE-boots a diskless UEFI VM through Kea and iVentoy.
