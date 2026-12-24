# Emerald migration and the home-environment port (handoff)

Status: **planned** (2026-11-20). Audience: the implementing agent (Codex)
and the maintainer. Read `AGENTS.md` and `docs/plan.md` first.

Beads:
- epic `nch-sny.37`: port the operator's home environment from unified;
- children of `nch-sny.20`: the emerald system port and switch.

`beads-q show <id>` has the acceptance criteria for each.

## Why two parts

Emerald is the maintainer's daily desktop as well as the fleet's binary
cache and inference box. Its home-manager environment comes from unified,
and none of it exists here yet:
- **unified:** about 125 Nix files under `users/deepwatrcreatur/` and
  `modules/home-manager/`, plus user-level sops secrets;
- **here:** `user-server` gives bash, fish and htop.

Unified has no standalone `homeConfigurations` entry for the operator on
emerald, so the system can't move to clan while the home stays on unified.
The home environment has to be ported first (part 1). Phoenix needs the
same port before its migration.

The repo rule from `nch-sny.9` applies: **port modules into this repo; don't
import unified's source.** `inputs.unified` is `flake = false` and exists
only for the inventory comparison.

## Decisions already made (maintainer, 2026-11-20)

| Topic | Decision |
|---|---|
| Desktop | Keep KDE Plasma 6 + SDDM autologin, as today |
| SSH | Keys only: `PasswordAuthentication = false`, root by key only (fleet baseline). Unified's attic-cache module enabled password and root login; drop that. Graphical autologin and key logins are unaffected. |
| Legacy cache | Drop nix-serve (5000) and the nginx caching proxies (8080/8081). Nothing references them, and the nginx access log has been empty since 2026-09-16. Keep atticd (5001) and Attic Observatory (8082). |
| Switch | `boot` + reboot when the maintainer chooses; the previous generation stays in the boot menu. Not a live switch of the running desktop. |

## Reference build

Unified main builds emerald to the same closure as the running system
(`diff-closures` empty on 2026-11-20). Use it as the comparison target:

```bash
nix build github:deepwatrcreatur/unified-nix-configuration#nixosConfigurations.emerald.config.system.build.toplevel
```

nixpkgs differs (unified 2026-08-12, here 2026-11-16), so compare by name,
not by store path:
- systemd units (`ls $sys/etc/systemd/system`);
- `/etc` files;
- `environment.systemPackages` names;
- `home.packages` and `home.file` names;
- `fileSystems`, `boot.kernelParams` and `boot.kernelModules`;
- firewall ports.

Each difference must be either intended (one of the decisions above) or
fixed.

## Part 1: home-environment port (epic `nch-sny.37`)

Port into den aspects with `homeManager` classes, grouped as in unified:

| Group | Unified sources | Notes |
|---|---|---|
| Method and check | — | A flake check comparing the ported HM config for `deepwatrcreatur` on a fixture host against unified's emerald HM config: package names, `home.file` targets, `programs.*.enable`. Write this first; every later PR must keep it passing for its area. |
| Flake inputs | unified `flake.nix` | Only what the Linux home uses. Candidates: zellij-vivid-rounded, llm-agents, llm-agents-herdr-app (herdr-app and herdr-core; see nch-sny.37.8), herdr, worktrunk, jj-starship, beads-rust, dmux-flake, fnox, nix-iodyne, nix-frankenterm, nix-cmux-tui, nix-index-database, hunk, plasma-manager, nix-whitesur-config. Check each against actual use. |
| Shell and CLI | `modules/home-manager/common/{fish,starship,atuin,bat,eza,fd-enhanced,fzf,ripgrep-enhanced,tmux-enhanced,helix,nushell,jj,just,grc,*-aliases,motd,platform,packages,env}.nix`, `modules/home-manager/{git,git-ssh-signing,ssh-agent}.nix`, `common/ssh-*.nix` | Largest group; split into two PRs if needed. |
| Developer and agents | `users/deepwatrcreatur/aspects/developer.nix`, `common/{coding-agents,agent-guards,beads,herdr,dmux,worktrunk,cass-session-search,orca-ide,npm,cargo-binstall,comma,repo-updater,nix-user-config,fnox,iodyne,frankenterm,cmux-tui}.nix` | `t3code-daemon` is already in `modules/_hm`. |
| Desktop user apps | `ghostty/`, `zen.nix`, browsers (Firefox, Chrome, Vivaldi), `bitwarden-cli.nix`, `rbw.nix`, `fastfetch.nix`, `linuxbrew.nix`, `rclone-scripts.nix`, `kde-plasma.nix` (plasma-manager) | `kde-plasma.nix` is imported by unified's `plasma-session-base`. |
| User secrets | unified user secrets and agenix copies | User-owned Clan vars for GitHub, Atuin, API keys, Gemini OAuth, rclone, and Bitwarden data. GPG recovery stays with the operator. Technitium automation bootstraps its own API token, and Bitwarden can establish a fresh session. |
| Verification | — | Deploy the ported user environment to `clan-spike` and log in. Shells, git signing, agents and secrets must work. |

Leave out darwin-only modules (`common-darwin.nix`, `attic-client-darwin`,
`xbar`, `env-darwin`), unused desktops (gnome, cinnamon, mate, xfce, lxde,
hyprland, rofi) and other hosts' files.

### Regenerate the Home Manager reference snapshot

From the homelab worktree, evaluate unified at the pinned reference revision.
This uses unified's own lockfile and extracts package names, enabled file
targets, and enabled programs for the operator on Emerald.
The inventory skips deprecated program aliases such as `programs.exa`.
It records `programs.eza` once, and options moved to `services` are outside
the enabled-program comparison.

```bash
set -o pipefail
snapshot=$(mktemp)
nix eval --impure --json --expr '
  let
    unified = builtins.getFlake "git+file://${builtins.getEnv "HOME"}/flakes/unified-nix-configuration?rev=95d9b0ac1eaa2d0897ba399b3cafa0ae62bece4e";
    inventory = import ./checks/emerald-home-inventory.nix;
  in inventory unified.nixosConfigurations.emerald.config.home-manager.users.deepwatrcreatur
' | jq -S . > "$snapshot" &&
  cp "$snapshot" checks/emerald-home-reference.json
rm "$snapshot"
```

Update the pinned revision here if the baseline changes. To inspect the Clan
fixture's inventory, run
`nix eval --json .#legacyPackages.x86_64-linux.emeraldHomeInventory | jq -S .`.
As each group is ported, review the observed differences printed by the
parity check and update `checks/emerald-home-expected-differences.json`.
Run `nix build --no-link .#checks.x86_64-linux.emerald-home-parity` and
`nix flake check --no-build` to validate the result.

### Linux Home Manager input pins

The input port reuses unified's locked revisions for the Emerald baseline.
The shell and CLI port uses `jj-starship` and `zellij-vivid-rounded`.
Developer tooling uses `dmux-flake`, `fnox`, `hunk`,
`llm-agents`, `nix-cmux-tui`,
`nix-deepseek-harness`, `nix-frankenterm`, `nix-index-database`,
`nix-markit`, `qmd` and `leaf`. Desktop integration uses
`plasma-manager` and the existing `nix-linuxbrew` and `zen-browser` pins.
RTK itself comes from `llm-agents`; the former `nix-rtk` flake is
retired and its hook module inlined in the developer aspect
(nch-sny.71).

The `leaf` input is pinned to a revision that builds with the fleet's Rust toolchain.
The Emerald parity check no longer reports `fnox-check` as an extra package.

Worktrunk and beads-rust come from unified's release-binary package
definitions. WhiteSur is wired into Phoenix, and Iodyne is absent from
Emerald's evaluated home inventory. Each of those choices follows the
audited Emerald configuration at the reference revision.

User-side profiles stack by what a host is for:

| Aspect | Adds | Hosts |
|---|---|---|
| `user-server` | bash, fish, htop | every host, including containers |
| `user-operator` | the terminal environment: prompt, history, multiplexers, Helix, Git, monitoring and file tools, comma | quartz, and workstations through the next row |
| `user-workstation-shell` | language servers and formatters, Clan Just recipes, meld, ansible and other development packages | workstations |

`host-diagnostics` is a system aspect for physical hosts: mtr, perf,
iftop, sensors and similar, available to root without Home Manager.
Routers do not include it.

The `emerald-home-eval` fixture delivers the `user-workstation-shell`
aspect to the operator through den. The inventory covers Starship, Jujutsu,
bat, eza, fzf, rename, zoxide, Atuin, the enhanced fd and ripgrep
configurations, grc, tmux, the SSH login banner, Fish plugins, Nushell, Zsh,
terminal definitions for Ghostty and Kitty, Helix, shared CLI packages, Git
aliases and settings, and the SSH signing agent. The banner points at a
Clan build, and the shared shell environment sets `NH_FLAKE` to the Clan
main worktree. Git uses `gh-fnox` in the developer aspect. Atuin key
migration is tracked in `nch-sny.37.6`. The
shell aspect also enables the Zellij theme and Yazelix layout, Yazi, and
the existing `nh` cleanup schedule. nix-index and comma come
from `user-operator`, so quartz has them too.

The workstation SSH config generates aliases from Clan inventory and keeps
the operator's dynamic known-hosts file. The managed file contains pinned
public keys for legacy hosts. Migrated hosts use their canonical DNS name
for verification against the Clan SSH CA. The generated file replaces the
unified `ssh-known-hosts-manager` module, so its enable flag remains an
expected difference.

The [Git SSH doctor](./git-ssh-doctor.md) checks the workstation identity
used for GitHub transport and Git signing. The helper was added after the
pinned home inventory and is an expected extra package.

The workstation Just recipes use the Clan checkout in `NH_FLAKE`.
`build-nixos` builds a system closure and `test-nixos` previews that build.
`update`, `nh-update`, and `remote-switch` dispatch through `fleet-deploy`.
`remote-test` previews that dispatch. Secret operations follow the Clan vars
workflow in [secrets.md](./secrets.md).

The fixture also includes the `user-workstation-developer` aspect. Its first
group covers npm, Cargo, Worktrunk, TuiOS, Hunk, and QMD.
It also includes the pinned dmux, cmux-tui, FrankenTerm, and Herdr packages
and the local session search command. The fixture enables Herdr's desktop
app and captures the resulting user unit. Remaining developer tools are
tracked in `nch-sny.37.4`.

The `workstation-herdr-mobile` aspect enables the Herdr desktop app and
keeps the operator's user services running across logout. The
`emerald-herdr-mobile` flake check verifies `hc`, its autostart unit,
linger, the Bash login shell with interactive Fish, and the two
`herdr-mobile` public keys already authorized on Emerald. Include the
aspect only on workstations the mobile clients should reach. The live
mobile connection is verified on `clan-spike` in `nch-sny.37.7`.

The developer aspect also adds the Beads release CLI as `beads-rust`,
Orca IDE, and repo-updater. T3 Code uses Home Manager's program module and
the existing Clan daemon module for its user service and URL handler.
Coding-agent packages consume `llm-agents.packages.${system}` directly
(matching `herdr.nix`, preserving `llm-agents`' own package scope, and
hitting `cache.numtide.com`). Herdr's TUI, desktop app and core come from
that same pin, so the home carries one unstable Nixpkgs (the one
`llm-agents` locks); only the Intel Macs build the TUI from the `herdr`
input. `rtk` also comes from `llm-agents`, so the RTK hook module gets the
same build as the CLI. The developer aspect also wires RTK hooks and the
command guard into Home Manager activation. Fnox provides the GitHub CLI,
Bitwarden CLI, Claude, and Gemini wrappers. The generated config declares
public recipients and secret names. Credential seeding and preservation of
any existing writable fnox config belong to `nch-sny.37.6`. The Home
Manager Nix config enables flakes and Nix commands, while system cache
settings and credentials use the Clan NixOS aspects.

Goose CLI is omitted from the shared coding-agent package set because it is
not currently used, and its local Cargo build and test phase took over an hour.
It can be added back when needed.

The `user-workstation-desktop` aspect starts with Ghostty and its user unit,
Zed, Fastfetch, Firefox, Chrome, Vivaldi, and Flameshot. Firefox keeps
`~/.mozilla/firefox` as its profile path. The Emerald reference has no
enabled Zen configuration. The Home Manager side carries the existing
Linuxbrew command wrapper. System Linuxbrew setup belongs to the host port.
The desktop aspect also configures rbw and installs the rclone filter and
sync commands. The existing user rclone credentials are handled by the
secrets bead.

The Plasma-specific aspect adds Konveyor, Birdtray, Vicinae, and the Plasma
shortcuts. The fixture also includes the existing mpv configuration aspect
and checks the NeoHtop and Omasnap packages. The remaining inventory gaps
are the GPG public-key file and secret-management packages supplied by the
opt-in Clan workstation secrets aspect, and the retired SSH manager flag
documented above.
The fixture retains unified Emerald's evaluated Home Manager state version
of `25.11`. Carry it over when wiring the operator into the real host.

## Part 2: emerald system port (children of `nch-sny.20`)

Mapped from unified main on 2026-11-20.

### Host module `modules/hosts/emerald.nix`

- **Includes:** `nixos-base`, `console-password`, `nix-cache-auth`,
  `home-manager-users`, the ported user aspects, `desktop-media-players`,
  `t3code`, `orca-ide`, plus the new aspects below.
- **Hardware, verbatim:** copy `hosts/nixos/emerald/{disko,hardware-configuration,networking}.nix`
  to `machines/emerald/`.
  - Mounts must not change: btrfs subvolumes `@ @home @nix @snapshots`,
    `/big` by label, ZFS support with `networking.hostId = "49d7f964"`.
  - Don't add `machines/emerald/facter.json` in this step: clan would set
    `hardware.facter.reportPath` and change kernel modules. A facter switch
    can come later.
- **Host extras** from unified `den/hosts/emerald/default.nix`:
  - screen and iPhone mirroring (`nix-omarchy-*` inputs);
  - `programs.linuxbrew`, `programs.strata`, `nix-ld`;
  - the user's `linger`;
  - packages omasnap, flameshot, browsers;
  - `time.timeZone` and `i18n.defaultLocale = "en_CA.UTF-8"`.
- **`system.stateVersion`:** keep unified's value for emerald. Check the
  reference build; `attic-cache/configuration.nix` sets 25.05.

### New system aspects

| Aspect | From unified | Changes |
|---|---|---|
| `attic-server` | `hosts/nixos-lxc/attic-cache/modules/{build-server,configuration,users}.nix`, `den/aspects/attic-cache-*.nix` | Keep atticd (5001, settings, storage under `/var/lib/atticd`), `atticd-env`, `attic-init` (its client uses `http://127.0.0.1:5001`, since LAN DNS is not up when it first runs at boot; check `attic-init-loopback`), the `nixbuilder` user and `trusted-users`, `nix.gc` daily 3d, journald limits. Drop nix-serve, `nix-serve-keys`, nginx `cache-server`/`attic-cache` vhosts and their ports. SSH keys only. Drop the legacy `root@router` authorized key (routers hold no outbound keys). Keep the `nix-remote-builder` key so `remote-builder-client` hosts can build here. |
| `attic-observatory` | `modules/nixos/attic-observatory.nix` | `inputs.nix-attic-infra.nixosModules.attic-observatory`, theme x-dark, nginx on 8082. |
| `iperf3` | `modules/nixos/services/iperf3.nix` | Port the module; `bindProbeAddress` = emerald's IP from inventory. The start script waits up to 120 s for the LAN route and the unit has no start limit, because Clan disables wait-online (check `iperf3-boot-wait`). |
| `desktop-plasma` | `den/aspects/desktop-plasma.nix`, `modules/nixos/sessions/plasma-session-base.nix`, `plasma-kwallet-support.nix` | plasma-manager input; vicinae for the user. |
| `desktop-network-shares` | same name | gvfs, avahi, wsdd with pinned source port 37020 and firewall 3702/37020. |
| `synology-shares` | same name | CIFS automounts `/cloud`, `/storage` from 10.10.11.88; credentials from a clan var. |
| `rclone-client` | same name | rclone.conf from a clan var, linked for root. |
| `hardware-amdgpu-power-saving` | same name | Kernel params `amdgpu.ppfeaturemask=0xfff73fff amdgpu.runpm=0`. |
| `inference-ollama` | `den/aspects/inference-ollama.nix` | tesla-inference-flake module and overlays (`ollama-official-binaries`, `llama-cpp-tesla`, `gpu-tools`), the NVIDIA `legacy_580` driver for the Tesla P40, port 11434. |
| `inference-strata` | `den/aspects/inference-strata.nix` | `inputs.nix-strata.nixosModules.default`, overlay package `strata-inference-p40`, port 8000. |

### Secrets: agenix → clan vars

**GOTCHA:** unified's agenix installs emerald's secrets at
`/run/secrets/<name>`, which is sops-nix's directory under clan. They can't
coexist, so every one moves to a clan var in the same switch.

Import values with the documented pipe, never via disk:

```bash
age -d -i ~/.ssh/id_ed25519 secrets-agenix/<name>.age | nix develop -c clan-admin vars set emerald <generator>/<file>
```

| Unified agenix | Clan var |
|---|---|
| `attic-client-token` | `nix-cache-auth/attic-token` (existing shared generator; check it holds the same value) |
| `nix-ci-netrc` | none (`nix-cache-auth/netrc` retired with `cache.nix-ci.com` on 2026-12-19) |
| `attic-server-token` | new `attic-server/server-token` |
| `attic-jwt-secret` | new `attic-server/jwt-secret` (RS256 key, base64) |
| `github-token` | user-secrets group (part 1) |
| `rclone-conf` | new `rclone-client/conf` |
| `synology-smb-credentials` | new `synology-shares/credentials` (check the file exists in unified first) |

**SSH host key:** clan's `sshd` service keeps host keys in vars. Import
emerald's existing key, so other hosts' known_hosts and agenix recipients
don't break:

```bash
sudo cat /etc/ssh/ssh_host_ed25519_key | nix develop -c clan-admin vars set emerald openssh/ssh.id_ed25519
```

Check the generator and file names against `vars/per-machine/elitedesk/`.
`owner:claude`: this needs the maintainer and decrypted values.

### Switch and cleanup

1. Build, compare with the reference (above), fix or justify every
   difference.
2. With the maintainer: install the generation as the boot default
   (`clan machines update` with a boot action, or `nixos-rebuild boot` from
   the built closure). The maintainer reboots when convenient. The previous
   generation stays in the boot menu.
3. Verify after the reboot:
   - Plasma autologin and the user environment;
   - `attic` pushes and pulls from another host;
   - remote builds from a `remote-builder-client` host;
   - ollama and strata respond;
   - `/cloud` and `/storage` mount;
   - `systemctl --failed` is empty.
4. Remove emerald from unified in one coordinated change: den host, host
   files, agenix recipients plus a rekey, and the `inventory-matches-unified`
   pin here. Same pattern as `nch-sny.21`.

## Risks seen during mapping

- **nixpkgs jump** (August to November): Plasma, NVIDIA `legacy_580` and
  CUDA packages may change. Build the inference stack early.
- **Fleet substituters** point at emerald's Attic. A broken atticd slows
  every build, but hosts fall back to cache.nixos.org.
- **ConnectX-4 Lx:** emerald's card (firmware 14.32.1912) idles at about
  71 °C without direct airflow. It's unused today; add cooling before using
  it.
