# 0009: Self-hosted NetBird overlay, Caddy TLS for Rex and t3code, and Tailscale standby

Status: **Proposed** (2026-12-27, user direction).  
Context: bead `nch-sny.121`; rollout epic `nch-sny.122` (`nch-sny.122.1`–`nch-sny.122.4`).  
Related: [ADR 0003](0003-upstream-first.md), [ADR 0005](0005-fleet-alerting.md), [`docs/rex.md`](../rex.md), `nch-sny.116` (immediate Tailscale/Rex/t3code hardening), `nch-sny.120` (Caddy vhost audit).

---

## Context

Today the fleet splits identity and remote access across two planes:

- **Tailscale (SaaS control plane)** provides the WireGuard mesh, `10.10.0.0/16` subnet routing, `*.ts.net` device names, and `tailscale serve` HTTPS + caller identity for `rex` (`modules/aspects/rex.nix`) and `t3code` (`modules/aspects/t3code.nix`).
- **Authentik + Caddy on `deepwatercreature.com`** (`authentik-host`, `elitedesk`) provides OIDC, forward-auth, and Cloudflare DNS-01 TLS certificates for homelab web services.

Meanwhile:
- `modules/_nixos/router-primary-edge.nix` and `modules/aspects/router-role.nix` hardcode Tailscale CIDRs (`100.64.0.0/10`, `fd7a:115c:a1e0::/48`) in Caddy's `trusted` matcher.
- Moving interactive terminal and web tooling from raw static-key SSH up to real `*.deepwatercreature.com` TLS + Authentik-governed device/user identity requires a clear plan for **NetBird**, **Caddy**, **Authentik**, **`t3code`**, and **`rex`**.
- Inspecting `rex 1.0.1` (`rex login-server --help`, `rex server run --help`, and `inputs.rex/nixos-module.nix`) confirmed that Rex speaks HTTP/WebSocket over `https://`, but only authenticates callers via local Unix credentials, `ssh://`, or `tailscaled` `WhoIs()` (`tailnet://` / `tailnet-serve://` / `tsnet`). Plain TCP listeners require `--allow-anonymous` (which admits any caller reaching that port).

---

## Decision

1. **Adopt self-hosted NetBird on `deepwatercreature.com` with Authentik OIDC** as the primary overlay mesh and `10.10.0.0/16` subnet router (`nch-sny.122.2`).
   - NetBird's control plane (management, signal, relay, dashboard) runs under `deepwatercreature.com` behind Caddy with Cloudflare DNS-01 TLS and explicit gRPC/WebSocket proxy blocks.
   - NetBird authenticates devices and users via `authentik.deepwatercreature.com` OIDC (MFA, session expiry, single revocation point).
   - NetBird **Network Routes** advertise `10.10.0.0/16` with HA across routing peers (`elitedesk`, and `router-backup` or `emerald`), replacing Tailscale subnet routing.

2. **Factor overlay CIDRs into `inventory/networks.nix` (`homelab.networks`) and allocate a strictly disjoint NetBird IPv4 range** (`nch-sny.122.1`).
   - Both Tailscale and NetBird default to CGNAT `100.64.0.0/10` (`100.64.0.0`–`100.127.255.255`). Because Tailscale stays retained on standby, do **not** place NetBird anywhere inside `100.64.0.0/10` (a smaller slice inside CGNAT still overlaps Tailscale's allocation and risks duplicate peer IPs or conflicting routes).
   - Instead, assign NetBird a dedicated RFC 1918 prefix outside Tailscale's range and disjoint from every other fleet network in `inventory/networks.nix` (`lan` `10.10.0.0/16`, `management` `192.168.100.0/24`) and host container bridges (`10.88.0.0/16`, `172.16.0.0/12`) — for example **`10.100.0.0/16`** — and assert disjointness in a flake check.
   - Drive Caddy's `trusted` matcher from `homelab.networks` instead of hardcoded Tailscale CIDRs.
   - Once NetBird advertises `10.10.0.0/16`, disable `--accept-routes` on Tailscale clients (or stop advertising `10.10.0.0/16` from Tailscale) so clients never carry competing subnet routes.

3. **Move `t3code` off `tailscale serve` onto Caddy TLS + Authentik forward-auth over NetBird** (`nch-sny.122.3`).
   - Serve `t3code` at `https://t3code-emerald.deepwatercreature.com` / `https://t3code-phoenix.deepwatercreature.com` behind NetBird + Authentik forward-auth.
   - Close LAN TCP port `3773` (coordinates with `nch-sny.116`).

4. **Serve Rex over local per-host Caddy TLS → `0660` Unix socket on `emerald` and `phoenix` over NetBird** (`nch-sny.122.4`).
   - Do **not** proxy plain HTTP across the LAN from `elitedesk`, and do **not** enable `allowAnonymous` on a loopback TCP port (where any local process could open a shell as `deepwatrcreatur`).
   - Instead, run a minimal local Caddy on `emerald` and `phoenix` terminating real Cloudflare DNS-01 TLS for `rex-emerald.deepwatercreature.com` and `rex-phoenix.deepwatercreature.com`, proxying to a dedicated Unix socket exposed by `deepwatrcreatur`'s personal Rex server (`--extra-listen unix:///run/rex-caddy/server.sock`, `--socket-mode 0660`, group `caddy`).
   - Restrict the Caddy HTTPS port in host `nftables` to the NetBird CIDR, and restrict NetBird peer ACLs so only the Authentik-authenticated `admin-devices` group (operator Macs, iPhone, iPad, workstations) can reach `rex-hosts:443`.
   - Point `Rex.app` and `rex` CLI at `https://rex-emerald.deepwatercreature.com` as the Rex Home server (valid public CA cert, no `*.ts.net` name).
   - For the Intel Macs (`pyrite`, `amethyst`), either mirror the local Caddy → Unix socket pattern or connect over NetBird via `ssh://deepwatrcreatur@<mac>`.
   - **Upgrade path:** If upstream `rex` later adds OIDC, bearer tokens, trusted proxy headers, or mTLS client-cert support, enable it in Caddy/Rex without changing the URL or Unix-socket topology.

5. **Keep Tailscale quietly available on the LAN (`elitedesk` and on-demand)** rather than deleting all Tailscale capability.
   - Acts as an **out-of-band, cloud-hosted break-glass path** that does not depend on `authentik-host` or Caddy: if a bad Authentik or Caddy deploy blocks expired NetBird devices from re-authenticating while away from home, Tailscale still provides recovery access.
   - Remains available if a future application strictly requires `tsnet` or `tailscale serve`.

---

## Security & operational invariants

- **`authentik.deepwatercreature.com` must stay publicly reachable.** If Authentik were restricted to NetBird-only, a roaming device whose NetBird session expired would be unable to complete OIDC re-login.
- **Do not put Authentik browser `forward_auth` in front of Rex.** `Rex.app` and the `rex` CLI are API/WebSocket clients and cannot follow `302` browser OIDC redirects; Rex relies on NetBird peer ACLs + local Caddy TLS + the `0660` Unix socket.
- **Keep NetBird control-plane routes explicit in Caddy.** Management/signal gRPC and relay WebSocket paths need dedicated Caddy handlers rather than generic HTTP presets.
- **Preserve [ADR 0005](0005-fleet-alerting.md) firewall boundaries on `wt0`.** Exporter scrape ports must remain restricted to the routers regardless of overlay interface (`tailscale0` or NetBird `wt0`).
- **Trust boundary note for Rex:** On a single-user personal homelab where only the operator's Authentik-authenticated devices sit in `admin-devices`, NetBird peer ACL + local Caddy TLS + `0660` Unix socket is strong. If the NetBird admin group is ever shared with other people, do not share that Rex endpoint without per-user authentication inside Rex.

---

## Rollout plan (`nch-sny.122`)

| Order | Bead | Scope |
|---|---|---|
| Immediate (independent) | `nch-sny.116`, `nch-sny.120` | Tighten existing Tailscale/Rex/t3code boundaries and audit non-restricted Caddy vhosts before migration. |
| 1 | `nch-sny.122.1` | Lift hardcoded Tailscale CIDRs into `homelab.networks`; wire Caddy `trusted` matcher from it. |
| 2 | `nch-sny.122.2` | Deploy self-hosted NetBird on `deepwatercreature.com` with Authentik OIDC, non-overlapping IPv4 CIDR, HA `10.10.0.0/16` Network Route, and `wt0` firewall check. |
| 3 | `nch-sny.122.3` | Move `t3code` off `tailscale serve` to Caddy TLS + Authentik forward-auth over NetBird; close LAN port `3773`. |
| 4 | `nch-sny.122.4` | Serve Rex on `emerald` and `phoenix` via local Caddy TLS → `0660` Unix socket over NetBird; leave Tailscale standby on `elitedesk` / on-demand. |
