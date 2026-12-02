# `unified-nix-configuration` Retirement Tracker

Tracks every remaining dependency on `inputs.unified` and `inputs.unified-pve` in `nix-clan-homelab` (created from roundtable review `nch-sny.55`, bead `nch-sny.60`) and defines explicit kill conditions so `unified` can be cleanly dropped once the final host migrates.

## Remaining `inputs.unified` / `inputs.unified-pve` References

| Category | File & Line | Dependency | Replacement / Retirement Condition |
|---|---|---|---|
| Runtime module | `modules/_nixos/router-primary-edge.nix:123` | `inputs.unified + "/modules/nixos/services/iventoy.nix"` | Port `iventoy.nix` into `modules/_nixos/` (or `nix-router-optimized`) before dropping `inputs.unified`. |
| Runtime script | `modules/aspects/user-workstation-developer.nix:81` & `modules/beads-check.nix:8` | `inputs.unified + "/pkgs/beads-queue.sh"` | Vendor `beads-queue.sh` into `nix-clan-homelab` (or consume from `nix-agent-guides`) so workstations and checks no longer depend on `inputs.unified`. |
| Proxmox HM profile | `modules/aspects/proxmox-root-home.nix:22,115-117` | `inputs.unified-pve` (`overlays/packages.nix`, `users/root`, `modules/home-manager`, `profiles/home-manager/proxmox-root.nix`) | Replace with native `nix-clan-homelab` Proxmox root Home Manager aspect, then drop `inputs.unified-pve` and `flake.nix` transitional `agenix` pin (`flake.nix:237`). |
| Parity check | `modules/inventory.nix:362` → `inventory/check.nix` | `checks.inventory-matches-unified` | **Kill condition:** Delete `inventory/check.nix` and `checks.inventory-matches-unified` once zero active NixOS hosts remain with `status == "unified"` in `inventory/hosts.nix`. Do not add new ad-hoc translation tables (`doorbellNames`, `retiredHere`) beyond existing transitional exceptions. |
| Parity check | `modules/flake-inputs.nix:37` | `inputs.unified.outPath` input parity check | **Kill condition:** Delete alongside `inventory/check.nix` when `inputs.unified` is removed from `flake.nix`. |

## Final Retirement Checklist

When the last host in `inventory/hosts.nix` leaves `status == "unified"`:
1. Confirm all 3 runtime dependencies above (`iventoy.nix`, `beads-queue.sh`, `proxmox-root-home.nix`) are replaced locally.
2. Delete `inventory/check.nix`, `checks.inventory-matches-unified`, and `modules/flake-inputs.nix`'s `unified` comparison.
3. Remove `inputs.unified`, `inputs.unified-pve`, and transitional `agenix` / `cacheAliases` compatibility scaffolding from `flake.nix` and `modules/inventory.nix`.
4. Run `nix flake check` and verify zero references to `inputs.unified` remain.
