# Portable Agent-Fleet-Ops Control Plane & CI Worker Aspects

Tracked by bead `nch-p1gl`. Thin, reusable Den aspects wrap the portable upstream NixOS modules exported by [`agent-fleet-ops`](https://github.com/deepwatrcreatur/agent-fleet-ops/blob/main/docs/nixos-modules.md), keeping homelab host wiring cleanly separated from the reusable platform modules.

## Reusable aspects

| Aspect | File | Purpose |
| --- | --- | --- |
| `den.aspects.afo-fleet-pg-secret` | `modules/aspects/afo-control-plane.nix` | Shared, prompt-free Clan vars generator (`afo-fleet-pg`) producing the PostgreSQL role password (`pg-password`) and remote worker DSN (`remote-dsn`). |
| `den.aspects.afo-control-plane` | `modules/aspects/afo-control-plane.nix` | Local PostgreSQL (`pgwire` + `jsonb`), `sql/work_units.sql` + `sql/node_auth.sql` initialization, role password sync via stdin, 1-minute expired-lease reaper timer, and TCP 5432 firewall/HBA restricted to `emerald`. |
| `den.aspects.afo-incus-ci-profile` | `modules/aspects/afo-ci-worker.nix` | Declares both operator-enforced Incus profiles matching `afo/microvm_runner.py`: `afo-offline` (default, no NIC) and `afo-host` (isolated NAT bridge `afo-ci-br0`, never bridged onto `br-lan`), both with `security.nesting = false` and `boot.autostart = false`. |
| `den.aspects.afo-ci-worker` | `modules/aspects/afo-ci-worker.nix` | Multi-runtime `services.afo-worker.instances.{wasm,beam,microvm}` with desktop-safe `CPUWeight` / `MemoryHigh` / `MemoryMax` guardrails and explicit `AFO_INCUS_NONE_PROFILE` / `AFO_INCUS_HOST_PROFILE` environment pinning. |

## Opted-in homelab hosts

1. **`quartz` (control plane + primary always-on Incus worker):**
   - Includes `afo-fleet-pg-secret`, `afo-control-plane`, `afo-incus-ci-profile`, and `afo-ci-worker`.
   - Local workers run as `user = "afo"` over Unix-socket peer auth (`maxSlots = 4`, `ramMb = 16384`, `MemoryMax = 24G` on `quartz`'s 109 GiB RAM + 2 TB btrfs Incus pool).
2. **`emerald` (capped 7950X3D Incus burst worker; Buildbot stays primary for pure Nix):**
   - Includes `afo-fleet-pg-secret`, `afo-incus-ci-profile`, and `afo-ci-worker`, enabling `virtualisation.incus` (`dir` pool) and `networking.nftables`.
   - Connects to `quartz`'s PostgreSQL via Clan vars `dsnFile` (`afo-fleet-pg/remote-dsn`, never in `/nix/store` or argv).
   - Advertises `cpu-fast` with strict desktop protection across both the worker and Incus guest cgroup (`maxSlots = 2`, `limits.cpu.priority = 2`, and `CPUWeight = 20`, `MemoryHigh = 12G`, `MemoryMax = 16G` on `incus.service` as well as `afo-worker-microvm.service`).

## First-deploy sequence (after PR merges)

```sh
# 1. Generate the shared random PostgreSQL password + remote DSN once (no prompts):
nix develop -c clan-admin vars generate quartz
nix develop -c clan-admin vars generate emerald

# 2. Deploy control plane first, then burst worker:
nix develop -c fleet-deploy quartz
nix develop -c fleet-deploy emerald
```

## Chaos & failover verification

1. Verify `afo-board --pg-dsn "$AFO_PG_DSN"` shows `quartz` and `emerald` nodes registered with `wasm`, `beam`, and `microvm` slots.
2. Enqueue a `runtime = "nixos-microvm"` Work Unit with `--lease-seconds 15`.
3. Force-stop the active worker mid-run (`systemctl kill -s SIGKILL afo-worker-microvm` or inject packet loss via `tc qdisc add dev afo-ci-br0 root netem loss 100%`).
4. Verify `afo-lease-reclaim.service` re-queues the Work Unit after lease expiry, the surviving host claims it with `fencing_token = 2`, any stale completion from `fencing_token = 1` is rejected, and `afo-node-auth pg-verify` passes on the final signed `jsonb` receipt.
