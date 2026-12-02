# 02. Architecture & Code Review: `unified-nix-configuration` → `nix-clan-homelab` Transition

- **Status:** Closed
- **Date:** 2026-12-01
- **Bead:** `nch-sny.55`
- **IC:** Antigravity (Gemini)
- **Target revision:** `nix-clan-homelab` @ `6c0d15e`
- **Roster (all real CLI calls, one round, same prompt, read-only repo access):**
  - Codex: `codex exec -s read-only -`
  - Claude: `claude -p`
  - Copilot: `copilot -p`
  - OpenCode: `opencode run -m opencode/big-pickle`
  - No seat was degraded or rerun. All four seats returned `[satisfied]` on Q2; Q1 had two `[satisfied]` and two `[satisfied-conditional]` (both satisfied with the core architecture, conditional on fixing the `emerald` sub-flake deploy contract and burning down transitional `unified` seams).

## IC Fact-Check

Verified against `nix-clan-homelab` @ `6c0d15e`:
- **`emerald` deploy special case:** Confirmed across all four voices. `modules/deploy.nix` currently duplicates `[[ "$host" == "emerald" && -f ./nix-ci-worker/flake.nix ]]` in both `--diff` and deploy paths, silently falling back to the root flake (without the NixCI safe worker VM) if invoked outside repo root or without the sub-flake, while `scripts/fleet-status.py` always evaluates the root flake.
- **Remaining `unified` runtime imports:** Confirmed (`modules/aspects/user-workstation-developer.nix`, `modules/_nixos/router-primary-edge.nix`, `modules/aspects/proxmox-root-home.nix`, `modules/_packages/beads-queue.nix`).
- **Host lifecycle flags:** Confirmed (`migrated`, `clanCandidate`, `archived`, `includeSsh` are filtered independently by `den.nix`, `deploy.nix`, and `inventory/check.nix`).

## Convergence

### Q1. Structural health of the `unified` → `nix-clan-homelab` transition
- **Foundation is solid (unanimous):** Typed inventory (`inventory/hosts.nix` + `modules/inventory.nix`) → `den` aspects (`modules/den.nix`) → Clan machine lifecycle (`modules/clan.nix`) is a clean, well-documented separation of concerns. No structural rewrite is needed.
- **Top concrete seam to fix now (all 4 voices independently flagged `emerald`):** Make the `./nix-ci-worker` sub-flake deploy target data-driven, CWD-independent (anchored to git repo root), fail-closed (never silently fall back to root config omitting the worker), shared with `fleet-status`, and covered by unit tests.
- **Secondary cleanup before finishing migrations:**
  - Replace overlapping lifecycle booleans (`migrated`, `clanCandidate`, `archived`) with a single typed `status` enum + shared derived predicates, and replace self-comparing derived checks in `inventory/check.nix` with a real dispatch-table check against `fleet-deploy` (Claude + Codex).
  - Track remaining runtime imports from `inputs.unified` / `inputs.unified-pve` and document explicit retirement criteria for `inventory/check.nix` (Codex + Copilot + OpenCode).

### Q2. Tooling & script runtime choices (Python + Bash vs. Rust / Elixir / Go)
**Unanimous consensus across all four voices:**
- **Keep small standalone stdlib Python 3 scripts + Nix wrappers + stdlib `unittest` checks.** Every script (63–389 lines) is operator-facing and I/O-bound (SSH, Nix, keepalived).
- **Do NOT rewrite in Rust, Elixir, or Go.** Compiled toolchains add `cargoHash`/`vendorHash` friction and slower incident iteration for zero runtime gain; Elixir's BEAM runtime is a poor fit for short-lived CLIs.
- **Incremental typing/consolidation only if needed:** Add `mypy --strict` / dataclasses for the Nix↔Python JSON contracts (`HA_ROLLOUT_HOSTS`, `FLEET_STATUS_HOSTS`), and consider a small shared `fleetlib.py` (or moving `fleet-deploy`'s Bash dispatcher into Python) only if dispatch logic grows further.

### Q3. Follow-up Beads Opened (Do Now)
1. **`nch-sny.58`** (P1): `deploy/status: make emerald sub-flake deploy target data-driven, CWD-independent, and fail-closed`
2. **`nch-sny.59`** (P2): `inventory: unify host lifecycle booleans into status enum and add real fleet-deploy dispatch check`
3. **`nch-sny.60`** (P2): `migration: track and burn down remaining inputs.unified runtime imports and inventory/check.nix retirement`

**Deferred (until `unified` retirement / remaining migrations):**
- Delete `inventory-matches-unified`, `inventory/check.nix`, and `unified` / `unified-pve` inputs once the final host cuts over.
- Optionally port `fleet-deploy` Bash dispatcher into Python sharing a small `fleetlib.py`, and add `mypy --strict` over `scripts/`.
- Revisit `deploy-rs` vs. Clan rollback for routers only if Clan gains native post-activation rollback.

**Leave as-is:**
- `inventory` → `den` → `clan` layering; stdlib Python + `unittest` + Nix `runCommand` checks; `deploy-rs` for routers alongside Clan for other hosts; read-only `deploy-health` printing (never auto-running) rollback; isolating private `nix-ci` in `./nix-ci-worker`; `ha-rollout` standby-first design.

---

## Raw Appendix

### codex

````markdown
### Q1. Structural health [satisfied]

Keep the architecture. Typed inventory supplies host metadata, den composes host and user aspects, and Clan instantiates machines and owns their lifecycle. The distinction between `clanCandidate` and `migrated` lets you evaluate a candidate before granting it deploy authority. `inventory-matches-unified` catches drift against the pinned legacy inventory. A passing check establishes metadata parity at that pin, while cutover authority still comes from the migration process. [Inventory check](inventory/check.nix:88) · [den host selection](modules/den.nix:10) · [Clan machine wiring](modules/clan.nix:72)

**Emerald is the boundary to fix before cutover.** At `6c0d15e`, it is a candidate, so `fleet-deploy` and `fleet-status` exclude it. After `migrated` flips, the presence of `./nix-ci-worker/flake.nix` would select the worker-enabled system for deploy and diff. If the file is absent, both silently fall back to the root configuration, which omits the worker. Meanwhile, status always evaluates the root configuration, so it can report `behind` immediately after a successful worker-enabled deploy. The private sub-flake is a sound way to keep public CI independent of private credentials. The weakness is how the tools select the deployable system. [Emerald inventory](inventory/hosts.nix:130) · [Deploy dispatch](modules/deploy.nix:125) · [Status evaluation](scripts/fleet-status.py:67) · [Worker sub-flake](nix-ci-worker/flake.nix:5)

Retiring Unified also requires replacing runtime imports. The workstation beads wrapper and router iVentoy module still consume Unified code directly. Track those dependencies separately from the parity check so the last host cutover has clear exit criteria. [Beads wrapper](modules/aspects/user-workstation-developer.nix:81) · [iVentoy import](modules/_nixos/router-primary-edge.nix:123)

### Q2. Runtime choices [satisfied]

Keep stdlib Python for orchestration, parsing, and reporting, with Bash for thin Nix-generated launchers. Move deploy target selection and command construction into Python if that simplifies the shared contract. Typed records and explicit validation at JSON and subprocess boundaries would improve error handling while preserving fast operator iteration and the existing Nix packaging and fake-command tests.

Go would be the first candidate if distributing a standalone binary outside Nix became a requirement. Rust would buy stronger compile-time guarantees for modeled state at the cost of a Cargo build and more implementation work. Elixir’s supervision would pay off for a long-running controller, while these commands are short-lived. All three would still need to handle SSH, Nix, partial failures, and recovery explicitly. Keep separate operator commands and share the deployment contract beneath them. [Nix packaging](modules/deploy.nix:51) · [HA command tests](checks/ha-rollout.py:53)

### Q3. Prioritized action plan [satisfied]

1. **Do now, before Emerald cutover.** Define one deploy target record that supplies the backend, flake reference, and SSH identity to deploy, diff, and status. Fail clearly when the required worker flake cannot be resolved. Test candidate rejection, migrated dispatch, missing-flake failure, and status using the same target. Build the worker-enabled output in a credentialed environment before cutover.
2. **Defer until Unified retirement.** Replace the remaining runtime imports, including any pinned legacy inputs, then remove cross-repo parity checks and migration flags once their callers and authority rules have been retired.
3. **Leave as-is.** Keep the inventory/den/Clan split, the private worker extension, the separate operator commands, and the existing HA orchestration. Avoid a fleet-wide CLI rewrite. Fix the target contract first.

This was a read-only source review. I did not run Nix evaluations, build the private worker, or verify live host state.

````

### claude

````markdown
I'm writing up the review now. I read the core wiring files; the shell was gated, so I couldn't run `nix flake check` or list directories.

# Roundtable review — `nix-clan-homelab` @ `6c0d15e` (bead `nch-sny.55`)

**Basis for this review:** I read `flake.nix`, `modules/{clan,den,deploy,inventory}.nix`, `inventory/check.nix`, `nix-ci-worker/flake.nix` and the head of `inventory/hosts.nix`. I did not read the bodies of `scripts/*.py` or the aspects, and I ran no builds.

---

## Q1. Is the transition structurally healthy?

**Verdict: the foundation is sound.** One typed inventory feeds den, Clan, deploy and fleet-status, and the reasoning is written down in WHY/GOTCHA tags. The remaining problems are loose ends, not design flaws. Four of them should be fixed before more hosts migrate, because each new host makes them worse.

1. **Emerald is a hard-coded special case in Bash, and it depends on the current directory.** `modules/deploy.nix:128` and `:138` both test `[[ "$host" == "emerald" && -f ./nix-ci-worker/flake.nix ]]`.
   - **Possible failure:** if someone runs `fleet-deploy emerald` outside the repo root, or from a checkout without the sub-flake, the test fails silently. The script then falls through to `clan machines update emerald`. If clan finds the flake by searching upward, it would deploy emerald **without the NixCI worker VM**. I haven't confirmed whether clan searches upward.
   - The `deploy-rs` and `--diff` paths also use relative refs (`.#$host`).
   - **Fix:** add an inventory field such as `deployFlake = "./nix-ci-worker"` (or a third `deployBackend` value, `nixos-rebuild`), generate the dispatch case from it, `cd` to the repo root (`git rev-parse --show-toplevel`), and fail loudly if the sub-flake is missing.
   - **Also check:** `homelab.url = "path:.."` in `nix-ci-worker/flake.nix:5`. Confirm the sub-flake picks up the current checkout and not a stale `homelab` entry in its lock file. Otherwise emerald could be deployed from a different revision than every other host.

2. **Host lifecycle is three overlapping booleans, filtered in different ways.** The flags are `migrated`, `clanCandidate` and `archived`, plus `includeSsh`.
   - Each consumer filters differently:
     - den: `kind == "nixos" && (migrated || clanCandidate) && !archived` (`den.nix:12`)
     - deploy: `migrated && !archived && includeSsh && hasAttr clan.machines` (`deploy.nix:12`)
     - `check.nix`: `!archived || name == "clan-spike"`
   - Nothing stops invalid combinations such as `migrated && archived`.
   - **Fix:** replace the flags with one `status` enum (`unified | candidate | migrated | archived`) and put the derived predicates (`isComposed`, `isDeployable`) in `inventory.nix`.

3. **The check of derived metadata tests nothing.** `inventory/check.nix:39-48` repeats the formulas for `deployBackend`, `deployTarget` and `fqdn` from `inventory.nix:296-300` and compares the results to themselves. `checks.deploy-dispatch` (`deploy.nix:224`) only asserts two specific hosts.
   - **Fix:** delete both. Replace them with a check that asserts the generated `fleet-deploy` case table contains exactly the deployable hosts, each with the expected backend.

4. **Some state is attached to the wrong layer or depends on string conventions.**
   - The deploy backend is inferred from the `"router"` role string (`inventory.nix:300`), and borg clients are selected by the same string (`clan.nix:58`).
   - The routers are currently the only hosts backed up. That is a backup-policy decision hidden inside a role filter. Make it an explicit `backup` role or tag.
   - `clan.nix` maps only `x86_64-linux`. That is fine for now and already tagged GOTCHA.

**The boundary with `unified` is acceptable for a transition.** The pieces are a `flake = false` data import plus `inventory-matches-unified`. Two things add drag:
- A second pin, `unified-pve`, with its own revision.
- Special cases such as `doorbellNames`, `retiredHere` and `composedInUnified` keep piling up.

Every new exception in `check.nix` is a sign the check is past its useful life (see Defer).

**[satisfied-conditional: emerald dispatch is made data-driven and CWD-independent, and the `path:..` lock behaviour of the sub-flake is confirmed to track the checkout]**

---

## Q2. Python and Bash, or Rust, Elixir or Go?

**Recommendation: keep stdlib Python, with one standalone script per job. Don't rewrite in Rust, Elixir or Go.**

- **Packaging:** `writeScriptBin` plus a Python shebang costs nothing and needs no lock file or vendoring. A Rust or Go CLI adds a `cargoHash`/`vendorHash`, a rebuild on every edit, and a slower loop for changes made during an incident.
- **Workload:** every script waits on SSH, Nix or keepalived, never on the CPU. Rust's speed and static binaries buy nothing here.
- **Typing:** the real risk is the JSON contract between Nix and the scripts (`HA_ROLLOUT_HOSTS`, `FLEET_STATUS_HOSTS`). That is solved cheaply with dataclasses, `typing` and a `mypy --strict` check, not a new language.
- **Elixir:** a runtime this repo doesn't need for one-shot CLIs.

**Change this: the Bash in `fleet-deploy` has reached its limit.** It now parses arguments, dispatches, special-cases emerald, does a diff, runs the health check, and re-invokes itself for `--pair` (`HA_ROLLOUT_DEPLOY="$0"`). Note that `--pair` is only recognised as the first argument.
- **Fix:** move the dispatcher into Python (`scripts/fleet-deploy.py`), reading one generated `hosts.json` that holds target, alias, backend and flake ref.
- **Shared helpers:** the scripts would then import a small `fleetlib.py` for SSH with the host-key alias, the hosts JSON loader and subprocess error handling, instead of repeating them.
- **Keep them separate:** this is consolidation into a package, not a single monolithic CLI. Each script and its unittest stay separate.

**[satisfied]**

---

## Q3. Prioritised plan

**1. Do now**
1. Make the emerald and sub-flake deploy data-driven and independent of the current directory, and verify `path:..` locking (Q1.1). This is the only finding that could silently strip a service from a live host.
2. Replace the three lifecycle booleans with a `status` enum and shared predicates (Q1.2), before more hosts change state.
3. Delete the self-comparing checks and add a check that the dispatch table matches the inventory (Q1.3).
4. Generate one `hosts.json` from `deploy.nix` and use it for `statusHosts` and `vrrpPairHosts`, plus the dispatch cases once the dispatcher is in Python. Right now each one rebuilds the `user@target` string separately.
5. Add `mypy --strict` (or pyright) as a flake check over `scripts/`.

**2. Defer** (until unified retires or more hosts migrate)
1. Port the `fleet-deploy` Bash to Python sharing `fleetlib.py`. Worth doing, but only after item 1 lands, to keep each change small.
2. Delete `inventory-matches-unified`, `inventory/check.nix`, and the `unified` and `unified-pve` inputs. Delete `cacheAliases` and `agenix` too, once their consumers are gone.
3. Map non-x86 den hosts in `clan.nix` when the first one joins.
4. Prune the roughly 60 flake inputs, many of them for desktops. Consider moving workstation-only inputs into a sub-flake the way `nix-ci-worker` does, so router and server evaluation doesn't pull desktop inputs. Measure the evaluation cost first.

**3. Leave as-is** (resist over-engineering)
- Python plus stdlib unittest and Nix `runCommand` checks. No Rust, Go or Elixir rewrite, and no single typed CLI framework.
- `deploy-rs` for routers next to Clan for everything else. The split is justified by magic rollback.
- Health checks that print the rollback command but never run it (INVARIANT in `deploy.nix:166`).
- Isolating the private `nix-ci` input in a sub-flake. Keep the sub-flake; fix only how it is dispatched.
- `clan-admin` converting the operator's SSH key to an age key per invocation.
- The `ha-rollout` design: standby first, then the planned handover. It is new and tested, so let it prove itself in use before refactoring.

**[satisfied-conditional: the Do-now items are filed as beads under `nch-sny`; the order assumes no unrecorded live incident with emerald deploys]**

````

### copilot

````markdown
● Check repo state and line counts (shell)
  │ git log --oneline -1 && wc -l inventory/hosts.nix modules/inventory.nix modules/clan.nix
  │ modules/den.nix modules/deploy.nix scripts/*.py checks/*.py 2>/dev/null
  └ 22 lines…

● List aspects, nix-ci-worker, scripts, checks (shell)
  │ ls modules/aspects/ && echo --- && ls nix-ci-worker 2>/dev/null && echo --- && ls scripts &&
  │ echo --- && ls checks
  └ 99 lines…

● Read den.nix
  │ modules/den.nix
  └ 32 lines read

● Read deploy.nix
  │ modules/deploy.nix
  └ 229 lines read

● Read clan.nix
  │ modules/clan.nix
  └ 110 lines read

● Find inventory-matches-unified check (shell)
  │ grep -rl "inventory-matches-unified" --include=*.nix --include=*.py . 2>/dev/null
  └ 3 lines…

● Read check.nix
  │ inventory/check.nix
  └ 128 lines read

● Read inventory.nix
  │ modules/inventory.nix
  └ 316 lines read

● Count migration status (shell)
  │ grep -c "migrated = true" inventory/hosts.nix; grep -c "migrated = false" inventory/hosts.nix;
  │ grep -c "clanCandidate = true" inventory/hosts.nix
  └ 4 lines…

Now I have enough grounding in the actual code to deliver the review.

## Q1. Structural health of the `unified` → `nix-clan-homelab` transition

**Foundation is solid; two real weaknesses are visible now, not hypothetical.**

- **`inventory/check.nix` is the biggest latent liability.** It's a 129-line "translator" reaching into `unified`'s internals (`lib/hosts.nix`, `den/inventory/hosts.nix`, `lib/remote-builder.nix`, plus a hardcoded doorbell-rename table and a `retiredHere` list) to keep two inventories in lockstep. This is necessary duplicated-source-of-truth management during transition, but it is itself coupled to `unified`'s shape — any refactor on the `unified` side (which you don't control the pace of) breaks this check, not a real regression. It's already grown ad-hoc exceptions (`doorbellNames`, `retiredHere`, `composedInUnified`). This is the correct call for now (a check beats silent drift) but it needs an explicit kill condition, not just "unified retires."
- **`modules/clan.nix`'s `denHosts` filter (`intoAttr == []`)** is a clean, well-commented boundary between den (composition) and clan (lifecycle) — this is good, not leaky. The single `GOTCHA` about `den.hosts.x86_64-linux` hardcoding is honest and appropriately flagged, not a hidden landmine.
- **`modules/deploy.nix`'s emerald special case** (`nix-ci-worker` sub-flake override inside `fleet-deploy`) is a real leaky abstraction: deploy dispatch is supposed to be backend-driven (`clan` vs `deploy-rs` from `deployBackend`), but emerald silently bypasses that with a hardcoded `if [[ "$host" == "emerald" ... ]]` branch duplicated in both the `--diff` path and the real deploy path. It works and is well-commented, but it's the one host whose deploy path doesn't go through the declared backend abstraction — a second emerald-shaped host would mean copy-pasting this special case again.
- **`deployTarget`/`sshTarget` derivation logic in `modules/inventory.nix`** (VRRP LAN-address vs. SSH-target fallback) is subtle but centralized in one typed option with a clear GOTCHA comment — this is the right place for that complexity, not a smell.
- Only 11/~58+ hosts show `migrated = true` — the architecture is still early, but nothing about the current 11 migrations required bending the schema; `hostType` options are stable and generic enough for routers, workstations, and the emerald backup server alike.

**[satisfied]**

## Q2. Tooling & script runtime choices

Small Python + Bash is the right call here, not a gap to fix.

- Scripts are 63–389 lines, each operator-facing and I/O-bound (SSH, subprocess, JSON diffing) — exactly Python's sweet spot. A Rust/Go rewrite buys type safety you don't need yet (these aren't hot loops or concurrent services) at the cost of a compile step, cross-compilation concerns for Nix packaging, and slower iteration for a single maintainer doing homelab ops.
- The stdlib-`unittest` check per script is already lightweight and matches Nix's `runCommand` check pattern — no extra test framework dependency.
- `fleet-deploy` as a 229-line Nix-generated Bash wrapper is more defensible than it looks: it's thin dispatch glue (case statement + exec), not business logic — the actual logic (health diffing, HA rollout) is already pushed into Python. Rewriting *that* wrapper in Go/Rust would mean re-deriving `lib.escapeShellArg`-style safe interpolation from Nix data, which Bash + `writeShellApplication` already does well.
- Elixir has no leverage here — no concurrency/fault-tolerance need for operator-invoked, sequential CLI scripts.
- A single consolidated typed CLI (e.g., one Python Click/Typer tool, or a Go binary) becomes worth it only past ~6-8 scripts with shared subcommand structure and config loading — you're not there; each script currently has a distinct, narrow interface (`deploy-health before|after`, `ha-rollout`, etc.) invoked from Nix-generated wrappers, which is simpler than threading a shared arg-parser through Nix.

**[satisfied]**

## Q3. Prioritized action plan

**Do now:**
1. Add an explicit expiry/retirement condition to `inventory/check.nix` (a bead or comment naming exactly which `unified` PR/tag retires each clause) so it doesn't silently keep expanding special-cases as more hosts migrate.
2. Extract the emerald `nix-ci-worker` special case in `fleet-deploy` into a single named branch/function instead of two duplicated `if [[ "$host" == "emerald" ... ]]` blocks (diff path + deploy path) — same behavior, removes one place where the two can drift.

**Defer (until `unified` retirement / more hosts migrate):**
1. Don't touch `inventory/check.nix`'s structure further until `unified` stabilizes — any generalization now will just be re-done when the comparison surface shrinks.
2. Don't generalize the emerald special case into a "per-host deploy override" mechanism until a second host needs one — one instance isn't a pattern yet.
3. Revisit whether `deployBackend` should become a 3-way enum (clan/deploy-rs/nixos-rebuild-direct) once emerald's pattern recurs, instead of patching `fleet-deploy` again.

**Leave as-is (resist over-engineering):**
1. Scripts stay small standalone Python + stdlib `unittest` — no framework, no CLI-builder library, no language rewrite.
2. `fleet-deploy`'s Bash dispatch — it's thin and Nix-generated correctly; a rewrite buys nothing.
3. `modules/inventory.nix`'s typed option schema — stable, well-documented, no changes needed for the remaining migrations.

**[satisfied]**


````

### opencode

````markdown
## Q1. Structural health of the `unified` -> `nix-clan-homelab` transition
**[satisfied-conditional: transitional seams are acceptable only while migration/retirement beads actively burn them down]**

- **Solid foundation/core boundaries.** Typed inventory is a real single source for host facts/derived targets: `inventory/hosts.nix`, `modules/inventory.nix:49-316` (`sshTarget`, `deployTarget`, `deployBackend`, router metadata). Den composes migrated/candidate NixOS hosts; Clan owns lifecycle/machines/SSHD/Borg; `x86_64-linux` limit is explicit (`modules/den.nix:14-31`, `modules/clan.nix:15-110`).
- **Good guardrails.** `inventory/check.nix` compares active inventory/topology/roles against pinned `unified` inputs, wired as `checks.inventory-matches-unified` (`modules/inventory.nix:307-314`, `inventory/check.nix:1-128`). Deploy dispatch backend is asserted (`modules/deploy.nix:224-228`), and deploy-rs router safety knobs are documented (`modules/deploy-rs.nix:17-43`).
- **Structural weaknesses / fragile boundaries.**
  - **Transition coupling to `unified` is broad.** `flake.nix` pins `unified`/`unified-pve`; many modules import from them (e.g. `modules/_nixos/router-primary-edge.nix:123`, `modules/aspects/proxmox-root-home.nix:22-117`, `modules/_packages/beads-queue.nix:2-8`, `modules/aspects/user-workstation-developer.nix:81`). This is expected, but it is the main retirement blocker/risk.
  - **Emerald is a special-case seam.** It is `clanCandidate`, not `migrated` (`inventory/hosts.nix:130-149`), so `fleet-deploy` rejects it (`modules/deploy.nix:10-13,107-109`). But `modules/deploy.nix:126-145` already carries an emerald-specific `./nix-ci-worker` nixos-rebuild path, bypassing Clan/deploy-rs dispatch while still using deploy-health. The private sub-flake isolation is reasonable (`nix-ci-worker/flake.nix`, `modules/lib.nix:10-20`), but the dispatcher special case should stay narrowly scoped and gain an explicit test when emerald becomes deployable.
  - **Deploy surface is slightly wider than fleet-deploy surface.** `modules/deploy-rs.nix:11-43` creates deploy-rs nodes for all `flake.nixosConfigurations`, while `fleet-deploy`/`fleet-status` operate on migrated deployable hosts (`modules/deploy.nix:10-24,189-198`). Not wrong today, but it’s a boundary to keep intentional.
  - **`modules/deploy.nix` is doing three jobs** (Nix package wiring, Bash dispatch, check wiring) at 229 lines; still readable, but near the point where dispatch logic changes need more targeted tests.

## Q2. Tooling & script runtime choices (Python + Bash vs. Rust / Elixir / Go)
**[satisfied]**

- **Keep small standalone Python + Nix-wrapped Bash.** The scripts are small, testable, and stdlib-only: `deploy-health.py` 144, `fleet-status.py` 151, `ha-rollout.py` 389, `closure-diff.py` 93, `flake-update-diff.py` 334, `bead-reference.py` 63; matching `checks/*.py` exist (`checks/deploy-health.py` 212, `checks/ha-rollout.py` 396, `checks/fleet-status.py` 170). Nix packaging is trivial (`writeScriptBin`/`writeShellApplication`), and operator iteration is fast.
- **Bash wrapper is appropriate as glue, not business logic.** `fleet-deploy`’s Bash is mostly argument parsing/dispatch; the risky stateful logic is already in Python (`deploy-health.py`, `ha-rollout.py`). That split is good.
- **Do not rewrite to Rust/Go/Elixir now.** Tradeoffs: Rust/Go would add build/toolchain/packaging overhead, slower iteration for operators, and more code for the same small SSH/JSON/subprocess workflows; typing gains are modest because current scripts already have focused unit tests and simple data shapes. Elixir is a poor fit for one-shot CLI/Nix packaging and operator environments. A single typed CLI is only worth considering after unified retirement if shared models/arg parsing/JSON schemas duplicate across 4+ scripts; today it would be consolidation churn, not leverage.

## Q3. Concrete prioritized action plan
**[satisfied]**

1. **Do now (high leverage, low regret)**
   - **Burn down `unified` import seams deliberately.** Track and remove remaining `inputs.unified`/`unified-pve` file imports as hosts migrate; keep `inventory-matches-unified` until the source of truth moves (`inventory/check.nix`, `flake.nix`).
   - **Make emerald’s deploy path explicit/tested before it becomes migrated.** Add a dispatch/check case covering the `./nix-ci-worker` path semantics (health check, no magic rollback, expected flake ref/target) when `emerald.migrated` flips; keep the private-subflake boundary (`modules/deploy.nix:126-145`, `nix-ci-worker/flake.nix`).
   - **Keep deploy invariants enforced by tests/checks.** Preserve stdlib unittest checks for script changes; add assertions only where special cases exist (router deploy-rs, VRRP pair, emerald candidate).

2. **Defer (until unified retirement / remaining migrations)**
   - **Collapse transitional inputs and compatibility scaffolding.** Remove `unified`/`unified-pve`, `clanCandidate`-only transitional behavior, and legacy path imports once corresponding hosts are retired/migrated.
   - **Consider a small shared Python library/CLI only if duplication grows.** If scripts start sharing schemas/arg parsing/error models, extract common helpers first; do not jump to Rust/Go/Elixir.
   - **Revisit deploy-rs vs Clan rollback boundary after upstream movement.** Keep deploy-rs for routers until Clan rollback/post-activation checks cover the need (`docs/architecture.md`, `modules/deploy-rs.nix`).

3. **Leave as-is (explicitly resist over-engineering)**
   - **Den + Clan layering.** It cleanly separates composition from lifecycle (`modules/den.nix`, `modules/clan.nix`).
   - **Small Python stdlib scripts + Nix wrappers.** They match the problem size, are easy to package/test, and avoid unnecessary runtime/framework complexity.
   - **Existing HA rollout/deploy-health design.** The stateful Python + SSH JSON probes + pre/post snapshots are appropriately engineered for high-risk router rollouts (`scripts/ha-rollout.py`, `scripts/deploy-health.py`).

````
