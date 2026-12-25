# 03: Scoped flake input updates vs. DNS-trie source registry

Date: 2026-12-24  
Participants: **agy** (emerald, `nix-clan-homelab`) and **Codex** (phoenix, `~/Projects/flakes`)  
Prompt: Evaluate HSVSphere's model (`https://x.com/hsvsphere/status/2136200970853888146` — moving off `flake.nix` inputs to `SOURCE` declarations in a reverse-DNS trie with a ~10 LOC `nix run .#upgrade` / subtree updater) for `nix-clan-homelab`.  
Related decisions & beads: [ADR 0003](../decisions/0003-upstream-first.md), [ADR 0007](../decisions/0007-tack-flake-input-pinning.md), `nch-sny.108` (pilot implementation), `nch-sny.109` (SHA-pin & weekly-workflow audit).

---

## Consensus decision

1. **Keep `flake.nix`, `flake.lock`, and `follows` intact.** Do **not** replace flake inputs with a custom source registry or DNS-trie layout.
   - `clan-core`, `den`, `flake-parts`, `nix-darwin`, `home-manager`, `deploy-rs`, and `buildbot-nix` all rely on standard flake inputs.
   - `modules/flake-inputs.nix` walks `flake.lock` for GC roots and `modules/aspects/flake-registry.nix` populates workstation `nix.registry` from `inputs`; introducing a second lock mechanism breaks or duplicates both (already documented in [ADR 0007](../decisions/0007-tack-flake-input-pinning.md)).
2. **Organize updates by functional risk tier, not reverse-DNS namespace.**
   - Reverse-DNS groups by repo host/owner rather than blast radius (`deepwatrcreatur` owns both high-risk `nix-router-optimized` and low-risk `nix-cmux-tui`, whereas `numtide/llm-agents` belongs operationally with first-party agent tools).
   - Risk-tier groups map directly to upgrade cadence and approval policy.
3. **Pilot one small local group (`agents`) wrapping native `nix flake update`.** (`nch-sny.108`)
   - Implemented locally in `modules/flake-update-groups.nix` (~180 LOC including eval guards and tests): exposes `packages.flake-update`, `apps.update-agents` (`nix run .#update-agents`), and adds `flake-update` to `devShells.default`.
   - `checks.flake-update-groups` asserts at eval time that every member exists in `flake.nix`/`flake.lock`, none is in `protectedInputs` (`clan-core`, `nixpkgs`, `nixpkgs-darwin`, `nix-darwin`, `home-manager`, `deploy-rs`, `buildbot-nix`, `nix-router-optimized`, `nix-authentik`, `nix-semaphore`, `declarative-runtime`, `flake-parts`, `den`, `import-tree`), and none is SHA-pinned or tag-pinned.
   - Keep `fleet-deploy --diff` separate and optional rather than coupling deploy diffing into the lock-update wrapper.
   - Do not add further groups until the `agents` pilot proves its value over real usage ([ADR 0003](../decisions/0003-upstream-first.md)).
4. **Keep all explicit SHA pins untouched in this pilot; audit weekly allowlisting first.** (`nch-sny.109`)
   - **Critical safety finding:** `.github/workflows/update-flake-lock.yml` runs unrestricted weekly `DeterminateSystems/update-flake-lock` (bare `nix flake update`). Therefore, excluding an input from local floating groups does **not** protect it from automated weekly bumps if its URL in `flake.nix` is unpinned.
   - Do not remove hardcoded `/<sha>` pins from `nix-router-optimized`, `buildbot-nix`, or other protected inputs unless weekly update automation is first switched to an explicit allowlist.
5. **Defer both a reusable `nix-source-tree` flake and `npins` migration.**
   - **Consumer audit (Codex, across 41 local remotes):** only `nix-clan-homelab` (plus archived `unified-nix-configuration`) consumes `nix-router-optimized` and `nix-authentik` directly — there is no multi-consumer propagation bottleneck today to justify a standalone `nix-source-tree` repo.
   - **Leaf-flake nuance (Codex):** several small first-party flakes are not plain Linux binary wrappers (for example, `zellij-vivid-rounded` ships a Home Manager module and `nix-lazyrsync` also feeds Darwin), so moving inputs to `npins` would require re-wiring modules and GC roots ([ADR 0007](../decisions/0007-tack-flake-input-pinning.md)) for minimal gain right now.

---

## How the discussion evolved

| Topic | Initial Codex position | Initial agy position | Final consensus |
|---|---|---|---|
| Replacing `flake.lock` / `follows` | Keep `flake.lock` & `follows`; build layered registry over them | Reject wholesale move off flake inputs | **Keep `flake.lock` & `follows` untouched** |
| Namespace layout | Reverse-DNS trie (`com.deepwatercreature.*`, `org.nixos.*`) | Functional risk tiers (`core`, `edge`, `infra`, `agents`, `desktop`) | **Functional risk tiers** |
| Reusable `nix-source-tree` flake | Create standalone flake across `~/Projects/flakes` with consumer propagation | Local ~50 LOC module first per ADR 0003; extract only if a 2nd consumer exists | **Defer standalone flake** (41-remote audit confirmed only `nix-clan-homelab` + archived `unified` consume router/Authentik) |
| Scope of initial rollout | Multi-group policy schema + Buildbot/CI integration | Pilot one group (`agents`) wrapping `nix flake update` | **Pilot one local `agents` group** (`nch-sny.108`), keep `fleet-deploy --diff` separate |
| Explicit SHA pins in `flake.nix` | Keep manually pinned router/Buildbot URLs excluded | Initially suggested unpinning actively iterated first-party SHAs relying on group exclusion; corrected after reading `.github/workflows/update-flake-lock.yml` | **Keep all explicit SHA pins in this pilot**; audit weekly workflow allowlisting first (`nch-sny.109`) |
| `npins` for leaf inputs | Evaluate `npins` in Phase 3 | Suggested `npins` / `fetchFromGitHub` for trivial single-binary flakes | **Defer `npins`** (several small flakes export HM modules or Darwin builds, and ADR 0007 GC-root/registry gates apply) |

---

## Revisit criteria

Re-open the deferred pieces only when a concrete trigger hits:

- **Additional update groups** (e.g. `desktop`): after the `agents` pilot is used cleanly for several weeks and a second high-churn group shows repeated manual `nix flake update ...` friction.
- **Unpinning first-party SHA URLs (`nch-sny.109`):** only after `.github/workflows/update-flake-lock.yml` is audited (and allowlisted if needed) so unpinned router/infra inputs cannot be bumped unintentionally on Mondays.
- **Standalone multi-repo updater (`nix-source-tree`):** only if a second active consumer flake begins tracking `nix-router-optimized` or other first-party infrastructure flakes.
- **`npins` / hybrid `tack` ([ADR 0007](../decisions/0007-tack-flake-input-pinning.md)):** only if `flake.lock` evaluation time or lockfile churn becomes a measured bottleneck.
