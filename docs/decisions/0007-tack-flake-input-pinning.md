# 0007: Defer `manic-systems/tack` until post-migration; adopt hybrid model only

Status: **Accepted** (2026-12-01, `nch-sny.53`).
Context: [`flake.nix`](../../flake.nix), [`modules/flake-inputs.nix`](../../modules/flake-inputs.nix), [`modules/aspects/flake-registry.nix`](../../modules/aspects/flake-registry.nix), [`.github/workflows/update-flake-lock.yml`](../../.github/workflows/update-flake-lock.yml).

## Context

`flake.nix` currently declares **51 top-level inputs**, spanning four distinct categories:

1. **Core framework (8):** `clan-core`, `nixpkgs`, `flake-parts`, `den`, `import-tree`,
   `home-manager`, `deploy-rs`, `flake-utils`.
2. **Transitional migration pins (5):** `unified`, `unified-pve`, `fnox-pve`, `agenix`,
   `ssh-keys-manager` (to be retired as hosts leave `unified-nix-configuration` under `nch-sny.23`).
3. **Pinned-revision host/service inputs (10):** `buildbot-nix`, `nix-router-optimized`,
   `nix-whitesur-config`, `nixbit`, `nix-iodyne`, `nix-lazyrsync`, `nix-lightpanda`,
   `nix-omarchy-screen-mirroring`, `nix-omarchy-iphone-mirror`, `openlogi`.
4. **Peripheral homelab, desktop, and agent-tool flakes (28):** `agent-roundtable`,
   `niri`, `noctalia`, `zen-browser`, `nix-snapd`, `nix-linuxbrew`, `nightscout-tui`,
   `strata`, `tesla-inference-flake`, `nix-strata`, `dmux-flake`, `fnox`, `herdr`,
   `hunk`, `jj-starship`, `leaf`, `llm-agents`, `llm-agents-herdr-app`, `nix-cmux-tui`,
   `nix-deepseek-harness`, `nix-frankenterm`, `nix-index-database`, `nix-attic-infra`,
   `nix-markit`, `nix-rtk`, `plasma-manager`, `qmd`, `zellij-vivid-rounded`.

We evaluated [`manic-systems/tack`](https://github.com/manic-systems/tack) (`.tack/pins.toml` +
`.tack/pins.lock.json` + `.tack/default.nix`) as a way to group peripheral inputs,
support grouped updates/rollbacks, reduce boilerplate `follows` declarations, and
verify commit signatures.

## Findings from `manic-systems/tack`

Inspecting `manic-systems/tack`'s own `flake.nix`, `.tack/pins.toml`, and `.tack/default.nix`:

- **Flake-native pure resolver:** Tack's `.tack/default.nix` evaluates `type = "flake"`
  inputs in pure Nix with `follows`, `all_follow`, `groups`, `shorturls`, `tag` tracking,
  and `signedBy` verification.
- **Hybrid bridging:** `flake.nix` can keep core inputs in `flake.nix`/`flake.lock` and
  pass `flakeInputs = args` into `(import ./.tack) { flakeInputs = args; }` so Tack-managed
  inputs can `follows = { nixpkgs = "nixpkgs" }` against `flake.lock`'s `nixpkgs`.
- **Repo-specific integration points in `nix-clan-homelab`:**
  1. **GC roots / offline eval (`modules/flake-inputs.nix`):** Currently walks `../flake.lock`
     directly via `builtins.genericClosure` to build `packages.flake-inputs`. Any input moved
     to `.tack/pins.lock.json` would silently drop out of GC roots unless `modules/flake-inputs.nix`
     is extended to union Tack-resolved `outPath`s and their transitive inputs.
  2. **Workstation flake registry (`modules/aspects/flake-registry.nix`):** Populates
     `nix.registry` on workstations from `lib.filterAttrs (_: lib.isType "flake") (removeAttrs inputs [ "self" "nixpkgs" ])`.
     Hybrid adoption requires passing the merged `inputs` attrset into `flake-parts` and
     verifying Tack-resolved flakes preserve `_type = "flake"` (and pass `checks.flake-registry`).
  3. **Weekly update automation (`.github/workflows/update-flake-lock.yml`, `nch-a9a.4`):**
     Currently uses `DeterminateSystems/update-flake-lock`, which updates `flake.lock` only.
     Introducing Tack adds a second lockfile and updater (`tack update`) that must be wired
     into CI (or split into grouped update PRs).
  4. **Ecosystem & timing:** `clan-cli`, `NixCI`, and `buildbot-nix` expect standard flake
     inputs for core framework dependencies. Meanwhile, `nix-clan-homelab` is still actively
     migrating hosts (`phoenix`, `emerald` cutover, `vaglio`, `podman`, `homeserver`,
     `authentik-host`) and carrying 5 transitional pins. Refactoring input plumbing mid-migration
     adds churn and merge-conflict surface across active host branches for no immediate operational win.

## Decision

1. **Defer `manic-systems/tack` adoption until post-migration** — specifically after the
   5 transitional pins (`unified`, `unified-pve`, `fnox-pve`, `agenix`, `ssh-keys-manager`)
   are retired under `nch-sny.23`.
2. **Do not replace `flake.lock` wholesale.** When revisiting post-migration, use the
   **hybrid model** only:
   - Keep the 8 core framework inputs (`clan-core`, `nixpkgs`, `flake-parts`, `den`,
     `import-tree`, `home-manager`, `deploy-rs`, `flake-utils`) in `flake.nix`/`flake.lock`
     so `clan-cli`, `NixCI`, and `buildbot-nix` remain unaffected.
   - Move peripheral homelab/desktop/agent-tool inputs into `.tack/pins.toml` organized into
     update groups (`homelab-services`, `desktop`, `agent-tools`, `cli-tools`) with `all_follow`
     for `nixpkgs` and `flake-utils`.

## Pre-adoption checklist (when revisiting post-migration)

Before merging a hybrid Tack spike PR, verify all four gates:

- [ ] Extend `modules/flake-inputs.nix` (and `checks.flake-inputs`) to retain both
      `flake.lock` sources and Tack-resolved `.tack/pins.lock.json` sources as GC roots.
- [ ] Verify `modules/aspects/flake-registry.nix` (`checks.flake-registry`) exposes
      Tack-managed flake inputs on workstations with no regression.
- [ ] Wire `tack update` (by group) into `.github/workflows/update-flake-lock.yml` so
      Tack pins do not go stale while `flake.lock` updates weekly.
- [ ] Confirm `nix flake check --no-build`, `NixCI`, and `clan-cli` pass without `--impure`.
