# `unified-nix-configuration` Retirement Tracker

Tracks every remaining dependency on `inputs.unified` and `inputs.unified-pve` in `nix-clan-homelab` (created from roundtable review `nch-sny.55`, bead `nch-sny.60`) and defines explicit kill conditions so `unified` can be cleanly dropped once the final host migrates.

## Remaining `inputs.unified` / `inputs.unified-pve` References

| Category | File & Line | Dependency | Replacement / Retirement Condition |
|---|---|---|---|
| Runtime module | `modules/_nixos/router-primary-edge.nix` | `modules/_nixos/iventoy.nix` + `modules/_packages/iventoy-free.nix` | **Done** — ported locally from `inputs.unified`. |
| Runtime script | `modules/aspects/user-workstation-developer.nix` & `modules/beads-check.nix` | `scripts/beads-queue.sh` | **Done** — vendored locally from `inputs.unified`. |
| Proxmox HM profile | `modules/aspects/proxmox-root-home.nix` | Native `proxmox-root-home.nix` + `modules/_packages/proxmenux.nix` | **Done** — replaced with native Home Manager aspect and dropped `inputs.unified-pve`, `inputs.fnox-pve`, and `inputs.ssh-keys-manager` from `flake.nix`. |
| Parity check | `modules/inventory.nix` → `inventory/check.nix` | `checks.inventory-matches-unified` | **Done** — deleted `inventory/check.nix` and `checks.inventory-matches-unified` now that zero active NixOS hosts remain with `status == "unified"`. |
| Parity check | `modules/flake-inputs.nix` | `inputs.unified.outPath` input parity check | **Done** — removed `inputs.unified` reference from `modules/flake-inputs.nix` and dropped `inputs.unified` from `flake.nix`, `flake.lock`, and `nix-ci-worker/flake.lock`. |

## Final Retirement Checklist

All `inputs.unified` and `inputs.unified-pve` dependencies have been removed from `nix-clan-homelab`:
1. All 3 runtime dependencies (`iventoy.nix`, `beads-queue.sh`, `proxmox-root-home.nix`) replaced locally.
2. `inventory/check.nix`, `checks.inventory-matches-unified`, and `modules/flake-inputs.nix`'s `unified` comparison deleted.
3. `inputs.unified`, `inputs.unified-pve`, `inputs.fnox-pve`, `inputs.ssh-keys-manager`, `inputs.agenix`, and `cacheAliases` removed from `flake.nix`, `flake.lock`, and `modules/inventory.nix`.
4. Borg backup clients are selected via explicit `"backup"` role in `inventory/hosts.nix` rather than inferred from `"router"`.
