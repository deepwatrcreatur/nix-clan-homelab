# pyrite (Intel hackintosh, nix-darwin)

pyrite is an Intel (x86_64-darwin) hackintosh running macOS 26 with
upstream Nix (not Determinate). It is a standalone
`darwinConfigurations.pyrite` (`modules/hosts/pyrite.nix`), not a Clan
machine: `modules/clan.nix` maps only x86_64-linux den hosts. Making it
one is bead nch-sny.74.

## Why it has its own package pins

- **nixpkgs `nixpkgs-26.05-darwin`** (`nixpkgs-darwin` input) and
  **nix-darwin 26.05**: 26.05 is the last nixpkgs release that builds
  x86_64-darwin, so pyrite stays on it while the Linux fleet moves on.
  `allowDeprecatedx86_64Darwin` silences the deprecation error.
- **llm-agents** has no x86_64-darwin outputs. Its `shared-nixpkgs`
  overlay builds the from-source agents (rtk, gemini-cli, crush, ...)
  against pyrite's nixpkgs. Agents that llm-agents only repackages from
  per-platform binaries are pinned from upstream's Intel builds in
  `modules/_darwin/intel-agent-binaries.nix`.
- **hunk** follows `nixpkgs-darwin` with an x86_64-darwin systems list
  (`hunk-darwin` input).
- **Homebrew** (via nix-homebrew, `modules/_darwin/homebrew.nix`) holds
  the GUI apps and a few CLIs. Homebrew no longer builds Intel bottles,
  so its formulae compile from source; casks still ship Intel builds.
  Apple-Silicon-only apps (raycast, mactop) are left out.
- **No Determinate-only nix settings** (`max-open-files`, `lazy-trees`,
  ...): nix-darwin's nix.conf validation fails the switch on them.

`checks.pyrite-darwin` (`modules/pyrite-check.nix`) evaluates the
configuration on Linux CI and asserts the pieces above. CI cannot build
darwin, so build on pyrite before switching.

## Build and activate

The checkout follows the fleet layout
(`modules/_hm/emerald-shell/project-layout.nix`):

```sh
mkdir -p ~/Projects/flakes ~/Projects/worktrees/nix-clan-homelab
git clone --bare git@github.com:deepwatrcreatur/nix-clan-homelab ~/Projects/flakes/nix-clan-homelab
git -C ~/Projects/flakes/nix-clan-homelab config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C ~/Projects/flakes/nix-clan-homelab fetch origin
git -C ~/Projects/flakes/nix-clan-homelab worktree add ~/Projects/worktrees/nix-clan-homelab/main main
sudo darwin-rebuild switch --flake ~/Projects/worktrees/nix-clan-homelab/main#pyrite
```

Cloning over SSH needs pyrite's key (`keys/deepwatrcreatur-pyrite.pub`)
added to GitHub; until then use
`https://github.com/deepwatrcreatur/nix-clan-homelab`.

Later switches: `sudo darwin-rebuild switch --flake "$NH_FLAKE#pyrite"`.

To build from phoenix without activating, copy the derivation over and
build it there:

```sh
drv=$(nix eval --raw .#darwinConfigurations.pyrite.config.system.build.toplevel.drvPath)
nix copy --derivation --to ssh-ng://pyrite "$drv"
ssh pyrite nix build --no-link "$drv^*"
```

The first switch installs Homebrew and every cask and brew; brews such as
mole and ccat compile from source, with go, so it takes a while.

## SMB shares

The `mount-homelab-shares` launchd agent runs at login (Aqua sessions
only). It waits up to 30 s for the Synology (`synology-dsm` in
`inventory/hosts.nix`) to answer on port 445, then opens
`smb://<nas>/cloud` and `smb://<nas>/storage` unless they are already
mounted under `/Volumes`. Finder does the mount, so the credentials come
from the login Keychain: mount each share once by hand and tick
"Remember this password in my keychain". Run `mount-homelab-shares` to
retry without logging out.

## Secrets

pyrite gets no Clan vars, so its fnox store starts empty. Store the
GitHub token and API keys with `fnox set` by hand until nch-sny.74 lands.
