# Portable Agent-Fleet-Ops Control Plane & CI Worker Aspects

Tracked by bead `nch-p1gl`. This layers thin, reusable Den aspects on top of the portable upstream NixOS modules exported by [`agent-fleet-ops`](https://github.com/deepwatrcreatur/agent-fleet-ops/blob/main/docs/nixos-modules.md), keeping all homelab-specific host wiring cleanly separated from the reusable platform modules.

## Reusable aspects

| Aspect | File | Purpose |
| --- | --- | --- |
| `den.aspects.afo-control-plane` | `modules/aspects/afo-control-plane.nix` | Local PostgreSQL (`pgwire` + `jsonb`), `sql/work_units.sql` + `sql/node_auth.sql` initialization, and 1-minute expired-lease reaper timer. |
| `den.aspects.afo-incus-ci-profile` | `modules/aspects/afo-ci-worker.nix` | Declares an isolated `afo-ci-br0` NAT bridge (never bridged onto `br-lan`) and the bounded `afo-ci-sandbox` Incus profile (`security.nesting = false`, `boot.autostart = false`, 4 CPU / 8 GiB cap). |
| `den.aspects.afo-ci-worker` | `modules/aspects/afo-ci-worker.nix` | Multi-runtime `services.afo-worker.instances.{wasm,beam,microvm}` with desktop-safe `CPUWeight` / `MemoryHigh` / `MemoryMax` guardrails. |

## Recommended homelab host split (opt-in, not activated automatically)

1. **`quartz` (primary always-on worker pool — recommended first):**
   - Already runs NixOS + Incus with ~80 GiB free RAM and a 2 TB btrfs `/var/lib/incus-pool`.
   - Include `afo-incus-ci-profile` and `afo-ci-worker` (plus `afo-control-plane` or point `dsnFile` at a dedicated Proxmox Postgres VM).
2. **`emerald` (optional 7950X3D burst worker — keep Buildbot for pure Nix):**
   - Keep Buildbot (`ci-buildbot-nix`) for hermetic Nix checks and Attic publishing.
   - If adding `afo-ci-worker` later for heavy non-Nix compilation (`cargo`, `clang`, `npm`), keep `maxSlots = 2`, strict `MemoryMax`, and isolated NAT networking (`afo-ci-br0`) so KWin/Plasma, Buildbot, and Tesla P40 inference stay protected.
3. **External / startup portability:**
   - Because `services.afo-control-plane` and `services.afo-worker` live upstream in `inputs.agent-fleet-ops.nixosModules.default`, any cloud or bare-metal NixOS host outside this homelab imports the exact same modules with zero `clan` or homelab dependencies.

## Chaos & failover test procedure (once enabled on a lab host)

1. Verify `afo-board --pg-dsn "$AFO_PG_DSN"` shows registered `wasm`, `beam`, and `microvm` nodes.
2. Enqueue a `runtime = "nixos-microvm"` Work Unit with `--lease-seconds 15`.
3. Force-stop the active worker mid-run (`systemctl kill -s SIGKILL afo-worker-microvm` or inject packet loss via `tc qdisc add dev afo-ci-br0 root netem loss 100%`).
4. Verify `afo-lease-reclaim.service` re-queues the Work Unit after lease expiry, a healthy peer claims it with `fencing_token = 2`, any stale completion from `fencing_token = 1` is rejected, and `afo-node-auth pg-verify` passes on the final signed `jsonb` receipt.
