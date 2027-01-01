# Agent operations

Practical notes for agents (and people) building, deploying and changing this
repo across the fleet. The rules themselves are in [`AGENTS.md`](../AGENTS.md);
this page covers where to run things and what tends to go wrong.

## Changing a shared web endpoint

Start with [the Paperless design and attribution](architecture.md#shared-web-endpoints).
Use this checklist when working on `homelab.webServices`.

1. Identify a fact repeated by at least two consumers. Check Clan, den and
   NixOS for an existing owner. Reuse `homelab.hosts` for addresses. Keep
   monitor conditions, card presentation and access rules in their consumers.
2. Trace both sides of the proxy. A LAN alias targets the gateway. Caddy
   targets the host listener, which forwards to a separate container port.
   Check DDNS, firewall rules, redirect URIs and storage separately. Never
   infer internet exposure, credentials or a data migration from a label.
3. For a refactor, record the affected system paths on the clean base and
   compare them with the same command on the branch. Investigate any change
   before claiming parity. For Paperless run

   ```sh
   nix eval --json .#nixosConfigurations --apply 'hosts:
     builtins.mapAttrs (_: h: h.config.system.build.toplevel.outPath)
       { inherit (hosts) quartz podman elitedesk router-backup; }'
   nix build --no-link .#checks.x86_64-linux.web-service-rules \
     .#checks.x86_64-linux.paperless-web-inventory \
     .#checks.x86_64-linux.dns-zone-synthesis \
     .#checks.x86_64-linux.homeserver-services \
     .#checks.x86_64-linux.podman-candidate
   ```

4. Add one service at a time. Test the rendered records, links, probes and
   listener, including missing or duplicate entries. Keep an independent
   expected value so a wrong declaration cannot pass just because all
   consumers agree. Document intentional changes and live impact in the PR.

## The checkout

- Work in `~/Projects/worktrees/nix-clan-homelab/main` (same path on every
  host). `~/Projects/flakes/nix-clan-homelab` is the bare repository. Older
  plain copies such as `~/flakes/nix-clan-homelab` are not git checkouts:
  leave them alone.
- The worktree normally sits on a detached HEAD at `origin/main`, because
  `NH_FLAKE` and `darwin-rebuild` read it. Before a change: `git fetch`,
  check `git status` is clean, branch from `origin/main`. Afterwards:
  `git switch --detach origin/main` and delete the local branch.
  `gh pr merge --delete-branch` offers to remove the worktree when its branch
  is checked out: decline, and switch back by hand.
- Nix flakes ignore untracked files: `git add` a new module before evaluating.

## Where to build and deploy

| Host | Kind | Build or deploy from |
| --- | --- | --- |
| emerald | NixOS, remote builder | emerald: `nix develop -c fleet-deploy emerald` |
| phoenix | NixOS desktop (niri) | emerald: `nix develop -c fleet-deploy phoenix` |
| pyrite, amethyst | nix-darwin, Intel | emerald: `fleet-deploy <mac>`, or on the Mac: `sudo darwin-rebuild switch --flake .#<mac>` ([`intel-macs.md`](intel-macs.md#deploying)) |

- The flake has no `x86_64-darwin` dev shell, so `nix develop`,
  `fleet-deploy` and `clan-admin` run on Linux only.
- Checks that build Linux packages while evaluating (most
  `checks.x86_64-linux.*`) need emerald. A Mac can evaluate
  `checks.x86_64-linux.pyrite-darwin`, which only reads configuration.
- Run long deploys detached, with a log, for example
  `setsid nohup sh -c 'nix develop -c fleet-deploy phoenix > ~/fleet-deploy-phoenix.log 2>&1' &`.
  Deploying emerald restarts the Rex server an agent may be driving it
  through; a detached deploy survives that.
- `clan machines update` runs `switch-to-configuration boot` and then
  `switch`. On phoenix the switch can fail once on
  `NetworkManager-wait-online` while NetworkManager restarts; `fleet-deploy`
  retries it ("activation returned 4 — retrying"). Judge the result by
  `Health check: OK`.
- On the first boot of a new install, a Home Manager unit can fail once
  with "cannot open connection to remote store daemon: Connection reset by
  peer": the parallel HM activations race Nix's one-time CA schema
  migration. The units restart on failure and succeed on the retry
  (nch-sny.101).
- Limine prints "Reminder: Remember to copy the limine-bios.sys file … or
  boot will fail!" on every phoenix deploy. The NixOS module installs
  `/boot/limine/limine-bios.sys` itself; the line is upstream's stock text.

## Watching an interactive Nix build

On phoenix and emerald, the `user-rom` Home Manager aspect adds
[rom](https://github.com/manic-systems/rom) alongside `nom`. To see the
dependency tree and remote builder activity, run this from the clan root.

```sh
rom --format tree build .#checks.x86_64-linux.flake-update-groups -- --no-link
```

Arguments after `--` go to Nix. Use `rom flake check` for a full interactive
check. The usual `nix`, CI and `fleet-deploy` commands are unchanged.

## Examining build problems

- **Evaluation errors first (no build):** inspect one option or derivation
  directly with `nix eval --show-trace .#nixosConfigurations.<host>.config.<option>`
  (or `nix eval --raw --show-trace .#checks.x86_64-linux.<name>.drvPath`).
  Avoid `nix flake check --no-build` here: `emerald`'s `buildbot-nix` module
  realises a patched source during evaluation (IFD), so `--no-build` fails with
  `path '...-source' is not valid`; run plain `nix flake check` on emerald for
  the full check.
- **Read the failing derivation's log before rebuilding:**
  `nix log /nix/store/<hash>-<name>.drv` (or
  `nix log .#checks.x86_64-linux.<name>`).
- **Reproduce narrowly on emerald:**
  - Stream live build logs for the single failing target:
    `nix build --no-link -L .#checks.x86_64-linux.<name>`. Add `--keep-going`
    only when you need to collect multiple failures in one run.
  - Keep the failed build directory when logs are not enough:
    `nix build --no-link -L --keep-failed .#<target>` on emerald, then inspect
    `/tmp/nix-build-<name>.drv-0` (delete it afterwards).
  - Use plain `nix build -L` / `nix log` in non-interactive agent runs.
    Interactive output monitors (`nom` and `rom`, above) are for humans
    watching build graphs in a TTY; do not wrap `fleet-deploy`, `clan`, or
    agent scripts with them.
- **Inspect Buildbot CI failures via its REST API** (no browser needed; works
  on `http://127.0.0.1:8010/api/v2` on emerald and
  `https://ci.deepwatercreature.com/api/v2` on the LAN/tailnet; `results`:
  `0` success, `1` warnings, `2` failure, `3` skipped, `4` exception):
  ```sh
  curl -fsS 'http://127.0.0.1:8010/api/v2/builders' | jq -r '.builders[] | [.builderid, .name] | @tsv'
  curl -fsS 'http://127.0.0.1:8010/api/v2/builders/<id>/builds?order=-number&limit=5' | jq -r '.builds[] | {buildid, number, results, state_string}'
  curl -fsS 'http://127.0.0.1:8010/api/v2/builds/<buildid>/steps' | jq -r '.steps[] | [.stepid, .name, .results] | @tsv'
  curl -fsS 'http://127.0.0.1:8010/api/v2/steps/<stepid>/logs' | jq -r '.logs[] | [.logid, .slug] | @tsv'
  curl -fsS 'http://127.0.0.1:8010/api/v2/logs/<logid>/raw'
  ```
- **Check daemon, builder, and OOM limits on emerald:** if builds stall or exit
  137, check remote-builder connectivity from clients
  (`nix store ping --store ssh-ng://emerald`), disk space
  (`df -h /nix/store /tmp`), and service logs on emerald
  (`journalctl -u nix-daemon -u buildbot-master -u buildbot-worker --since '1 hour ago' --no-pager`;
  `buildbot-worker` is capped at `MemoryMax=64G`, see
  [`self-hosted-ci.md`](self-hosted-ci.md#protecting-the-desktop)).
## Finding what sets an option

From the flake root:

```sh
nix run .#explain -- elitedesk networking.firewall.allowedTCPPorts
nix run .#explain -- phoenix home-manager.users.deepwatrcreatur.programs.git.enable
nix run .#explain -- podman services.caddy          # lists what is in there
```

It prints the option's type, where it is declared, and every file that sets
it, for NixOS, Mac and Home Manager options. It only evaluates: no builds, and
no contact with the machine, so it describes this checkout, not what is
deployed.

- Definitions that lost to a stronger one (`mkForce`, or a normal value over
  `mkDefault`) are not listed; Nix drops them.
- `--values` adds the values. Anything whose name or text looks like a secret
  is hidden, but that is a guess from words such as `password` and `token`, so
  read the output before pasting it anywhere public.
- An aspect defined in several files lists them all, joined by "or".

The idea of a configuration that can explain itself comes from
[HSVSphere's self.nix work](https://x.com/hsvsphere/status/2137936825217843354);
[our comparison](https://deepwatrcreatur.github.io/nix-infrastructure-research/notes.html)
is why this uses the ordinary module system.

## Flake inputs

- Linux `nixpkgs` follows `clan-core/nixpkgs`, so moving it means
  `nix flake update clan-core`. The Macs use `nixpkgs-darwin`. The weekly
  lock update (branch `update_flake_lock_action`) can conflict with a manual
  bump; whichever merges second re-locks.
- To update floating coding-agent and developer TUI inputs together without
  touching core framework, router, or SHA-pinned inputs, run
  `nix run .#update-agents` (preview with `nix run .#update-agents -- --dry-run`,
  or `nix develop -c flake-update --list`). Group membership and protection
  guards live in `modules/flake-update-groups.nix` (`nch-sny.108`,
  [discussion 03](discussions/03-flake-input-update-groups.md)).
- Prefer an input's own Home Manager or NixOS module (decision 0003), and let
  that module set its package: importing it twice through den makes a second
  `package` definition conflict.
- When an input needs a newer toolchain than 26.05 offers (Hex needs rustc
  1.97), drop its `inputs.nixpkgs.follows` instead of patching it, and say so
  in a `GOTCHA:` comment.
- A revision in a `flake.nix` URL is a deliberate freeze and has a `# WHY:`
  there. Everything else floats: the weekly update moves it, and `flake.lock`
  holds the revision. The weekly job has no allowlist, so an input that must
  not move by itself, like `nix-router-optimized`, needs the pin (nch-sny.109).

## Intel Macs

GUI apps come from Homebrew casks, CLI tools from Nix; the reasons and the
host-specific failures (privacy permissions on `darwin-rebuild`, reaching
amethyst) are in [`intel-macs.md`](intel-macs.md).

## MCP servers

`programs.roundtable-mcp` (on by default with the workstations' coding agents)
installs [roundtable-mcp](https://github.com/deepwatrcreatur/agent-roundtable)
and, at each activation, updates the `roundtable` entry in the configs of
Claude Code, Codex, agy and OpenCode. It leaves the rest of each file alone and
only warns about a file it cannot parse. t3code has no MCP settings of its own;
it runs those CLIs. The Intel Macs do not have it.

## Reporting back

Say what changed, what was built or tested and with what result, what was not
verified, and link the PR.
