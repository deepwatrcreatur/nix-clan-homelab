# Intel Macs (hackintoshes, nix-darwin)

The Intel hackintoshes run macOS 26 with upstream Nix (not Determinate).
pyrite (ASUS PRIME Z590-A) is the first. Each one is a standalone
`darwinConfigurations.<name>`, not a Clan machine: `modules/clan.nix` maps
only x86_64-linux den hosts. Making them Clan machines is bead nch-sny.74.

`modules/darwin-hosts.nix` builds one configuration for every inventory
host with `kind = "darwin"` and `system = "x86_64-darwin"`, all from
`modules/_darwin/intel-hackintosh.nix`. Host-only additions go in
`modules/_darwin/hosts/<name>.nix`, which is loaded if it exists.

## Adding another Intel hackintosh

1. Add an entry to `inventory/hosts.nix`, modelled on pyrite: `kind`,
   `system`, `addresses.ip`, and a `dhcpReservation` with the MAC of the
   NIC it boots on. The reservation reaches the routers with
   `fleet-deploy --pair`.
2. Run the bootstrap playbook on the new Mac (`ansible/darwin-bootstrap/`,
   see its README). It installs Nix, clones the repo, runs the first
   switch, sets up SSH, and installs the cache token and fnox secrets.
3. Register its SSH key as `keys/deepwatrcreatur-<name>.pub`, the way
   pyrite's is, and redeploy the hosts it should reach.

## Why the Intel Macs have their own package pins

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

`checks.pyrite-darwin` (`modules/pyrite-check.nix`) evaluates pyrite's
configuration on Linux CI and asserts the pieces above. CI cannot build
darwin, so build on the Mac before switching.

## Build and activate

The checkout follows the fleet layout
(`modules/_hm/emerald-shell/project-layout.nix`):

```sh
mkdir -p ~/Projects/flakes ~/Projects/worktrees/nix-clan-homelab
git clone --bare git@github.com:deepwatrcreatur/nix-clan-homelab ~/Projects/flakes/nix-clan-homelab
git -C ~/Projects/flakes/nix-clan-homelab config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C ~/Projects/flakes/nix-clan-homelab fetch origin
git -C ~/Projects/flakes/nix-clan-homelab worktree add ~/Projects/worktrees/nix-clan-homelab/main main
sudo darwin-rebuild switch --flake ~/Projects/worktrees/nix-clan-homelab/main#<name>
```

Cloning over SSH needs the Mac's key added to GitHub; until then use
`https://github.com/deepwatrcreatur/nix-clan-homelab`.

Later switches: `sudo darwin-rebuild switch --flake "$NH_FLAKE#$(hostname -s)"`.

To build pyrite from phoenix without activating, copy the derivation over and
build it there:

```sh
drv=$(nix eval --raw .#darwinConfigurations.pyrite.config.system.build.toplevel.drvPath)
nix copy --derivation --to ssh-ng://pyrite "$drv"
ssh pyrite nix build --no-link "$drv^*"
```

The first switch installs Homebrew and every cask and brew; brews such as
mole and ccat compile from source, with go, so it takes a while.

## Binary cache

emerald (x86_64-linux) cannot build darwin derivations, so each Intel Mac
builds its own system. `modules/_darwin/attic-cache.nix` makes them share
the results through emerald's attic cache:

- **Substitute**: `http://attic-cache:5001/cache-local` (public read) is
  added to nix-darwin's cache.nixos.org (which wins ties: priority 40
  against 41), with its key
  `cache-local:pTXN…` (from `GET /_api/v1/cache-config/cache-local`).
  `connect-timeout = 5` and `fallback = true` keep builds going when the
  LAN is out of reach.
- **Push**: the `attic-watch-store` launchd agent runs
  `attic watch-store cache-local:cache-local` and uploads every new store
  path. Paths cache.nixos.org already has are skipped (the cache's
  upstream key is `cache.nixos.org-1`). Log:
  `~/Library/Logs/attic-watch-store.log`.
- **Token**: the agent reads `~/.config/attic/push-token` through
  `token-file` in `~/.config/attic/config.toml`, and exits quietly until
  the file exists. Mint a token per Mac on emerald, then install it with
  the bootstrap playbook (or write the file with mode 0600 by hand):

  ```sh
  ssh emerald sudo atticd-atticadm make-token --sub <mac> --validity 1y \
    --pull cache-local --push cache-local
  ```

  Then start the agent: `launchctl kickstart -k gui/$(id -u)/org.nix-community.home.attic-watch-store`.

## SMB shares

The `mount-homelab-shares` launchd agent runs at login (Aqua sessions
only). It waits up to 30 s for the Synology (`synology-dsm` in
`inventory/hosts.nix`) to answer on port 445, then opens
`smb://<nas>/cloud` and `smb://<nas>/storage` unless they are already
mounted under `/Volumes`. Finder does the mount, so the credentials come
from the login Keychain: mount each share once by hand and tick
"Remember this password in my keychain". Run `mount-homelab-shares` to
retry without logging out.

## OpenCore EFI

The bootloader lives outside Nix, so `ansible/darwin-bootstrap` backs it
up (`--tags efi_backup`). It scans every GPT EFI partition plus every
mounted FAT volume, and archives each one holding `EFI/OC/OpenCore.efi`
to `/Volumes/storage/backups/opencore/<mac>/`, with a manifest recording
the partition UUID, the OpenCore version (from NVRAM) and the macOS
version. OpenCore does not record which device it booted from, so every
copy is kept.

On pyrite, OpenCore REL-105 is on the USB stick `EFI_HACK` (`disk5`, a
whole-disk FAT32 volume). The three internal EFI partitions (`disk0s1`,
`disk1s1`, `disk2s1`) are only checked once mounted.

- **SECURITY**: `config.plist` holds the SMBIOS serials (MLB, ROM,
  SystemSerialNumber). Backups stay on the NAS with mode 0600, never in
  git.
- A new board needs its own `config.plist` (ACPI, kexts, quirks). The
  backup is a starting point for it, not a drop-in. `--tags efi_restore`
  writes an archive onto one partition only with an exact confirmation
  (`tasks/efi_restore.yml`), and backs that partition up first.

## Secrets

The Intel Macs get no Clan vars, so their fnox stores start empty. Store
the GitHub token and API keys with the bootstrap playbook (`--tags
secrets`) or `fnox set` by hand, until nch-sny.74 lands.
