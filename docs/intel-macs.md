# Intel Macs (hackintoshes, nix-darwin)

The Intel hackintoshes run macOS 26 with upstream Nix (not Determinate).
pyrite (ASUS PRIME Z590-A) is the first, amethyst (ASRock Z170
Gaming-ITX/ac, RX 560) the second. Each one is a Clan machine with
`machineClass = "darwin"` (nch-sny.74), not a den host.

`modules/darwin-hosts.nix` registers every inventory host with
`kind = "darwin"` and `system = "x86_64-darwin"` as a Clan machine, all from
`modules/_darwin/intel-hackintosh.nix`; Clan builds
`darwinConfigurations.<name>` from this flake's `nix-darwin` input, so the
Macs keep nixpkgs-26.05-darwin. Host-only additions go in
`modules/_darwin/hosts/<name>.nix`, which is loaded if it exists.

## Adding another Intel hackintosh

1. Add an entry to `inventory/hosts.nix`, modelled on pyrite: `kind`,
   `system`, `addresses.ip`, and a `dhcpReservation` with the MAC of the
   NIC it boots on. The reservation reaches the router with
   `fleet-deploy elitedesk` (`fleet-deploy --pair` once there are two VRRP
   members).
2. Run the bootstrap playbook on the new Mac (`ansible/darwin-bootstrap/`,
   see its README). It installs Nix, clones the repo, runs the first
   switch, sets up SSH, and installs the cache token and fnox secrets.
3. Register its SSH key as `keys/deepwatrcreatur-<name>.pub`, the way
   pyrite's is, and redeploy the hosts it should reach. Add the same key on
   GitHub twice, as an authentication key and as a signing key: git on the
   Macs reaches GitHub over SSH and signs commits with it.
4. Join the Clan vars: pin its macOS host key as
   `keys/legacy-hosts/<name>-host-ed25519.pub` (from
   `/etc/ssh/ssh_host_ed25519_key.pub`), set `migrated = true` in its
   inventory entry, then run `nix develop -c clan-admin vars generate <name>`.
   That creates the machine's age key and re-encrypts the shared
   `workstation-user-secrets` to it (clan commits both). Open the PR; after
   it merges, `fleet-deploy <name>` uploads the key and switches the Mac.

### After Migration Assistant

A Mac set up from another Mac's Time Machine backup gets that Mac's Nix files
but not its `/nix` volume, so SSH and every Nix-installed tool break. Before
the bootstrap's `nix` step:

- move the dangling links in `/etc/ssh/sshd_config.d/` aside (sshd drops every
  connection until then) and run `sudo ssh-keygen -A`;
- boot out and move aside the copied `org.nixos.*` and `com.tailscale.*`
  LaunchDaemons;
- delete the `/nix` line from `/etc/fstab`, and move `/etc/static`, `/etc/nix`
  and `/etc/*.backup-before-nix` aside, or the Nix installer refuses to run.

The SSH host keys, `~/.ssh/id_ed25519`, `/Library/Tailscale` and
`/var/lib/sops-nix/key.txt` are the other Mac's too: replace them before
setting `migrated = true`.

`~/.config/fnox/clan-defaults.toml` is encrypted to the copied login key. Make
the new key beside the old one, put it in `recipients`, and run
`FNOX_AGE_KEY_FILE=<old key> fnox reencrypt -f -c <file>` before deleting the
old one.

## Deploying

`nix develop -c fleet-deploy <name>` runs `clan machines update`, which
uploads the machine's age key to `/var/lib/sops-nix/key.txt` and runs
`darwin-rebuild switch` on the Mac itself (phoenix cannot build
x86_64-darwin). SSH goes to `deepwatrcreatur@<ip>` with
`HostKeyAlias=<name>.deepwatercreature.com`, which the generated
known_hosts pins to the macOS host key (no Clan host certificate on
macOS). The health check reads launchd instead of systemd: a nix-darwin or
Home Manager job whose last run exited non-zero counts as failed.
`--diff` refuses a Mac and prints the command to diff on the Mac.
`fleet-status` reports the Macs with REBOOT `n/a (darwin)`.

- **Privacy permissions:** `darwin-rebuild switch` run by an agent can stop
  at `Could not write domain com.apple.universalaccess` (from
  `macos-defaults.nix`) after the agent's CLI updates, since macOS ties
  Full Disk Access to the exact app. Run the switch from a Rex tab
  (`rex window new rebuild -- sh -c 'sudo darwin-rebuild switch --flake .#pyrite'`),
  where Rex's own grant applies, or from your terminal.
- **Reaching amethyst:** its LAN address (10.10.11.163) has not answered
  from pyrite; its Tailscale address does. Check the host key against
  `keys/legacy-hosts/amethyst-host-ed25519.pub` (for example with a
  one-off `UserKnownHostsFile` built from it) rather than accepting it.
- **Homebrew refuses to install** while a directory under `/usr/local` is
  root-owned. Tailscale's installer leaves
  `/usr/local/share/man/man8/tssentineld.8`; `sudo chown -R "$USER"
  /usr/local/share/man/man8` clears it, as Homebrew's message says.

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
  Apple-Silicon-only apps (raycast, mactop) are left out. GUI apps whose
  nixpkgs 26.05 build lags a cask's current Intel build move to casks (iina,
  megacmd-app, neohtop); CLI tools stay in Nix, since moving them to formulae
  would mean source builds. meld stays in Nix while its cask (a community
  build) is older.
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

## Spaceman

[Spaceman](https://github.com/anomalyco/spaceman), Anomaly's tiling window
manager, ships Apple-silicon builds only; an Intel build is an open request
([anomalyco/spaceman#784](https://github.com/anomalyco/spaceman/issues/784)),
and no one publishes a signed Intel binary. It builds and runs on Intel from
source unchanged, so `programs.spaceman` (`modules/_darwin/spaceman.nix`,
enabled for every Intel Mac) builds it:

- **Build:** `modules/_packages/spaceman.nix` builds the tag pinned by the
  `spaceman-src` input with rustc 1.100.0 from `rust-overlay` (26.05 ships
  1.95). Update with `nix flake update spaceman-src` after changing its tag
  in `flake.nix`, then refresh `cargoHash`.
- **Install:** activation copies the unsigned `Spaceman.app` to
  `/Applications/Spaceman.app` and ad-hoc signs it, executables first and the
  bundle last (the reverse fails on Intel), and without the hardened runtime,
  whose library validation would refuse the unsigned Nix `libiconv` the
  binaries link. It reinstalls only when the store path
  (or the signing stamp in `spaceman.nix`) changes; the same build signs to the same code hash, so the
  Accessibility grant survives switches. After a version bump, macOS asks
  again: re-enable Spaceman under Privacy & Security › Accessibility.
- **CLI:** `spaceman` on PATH links into the signed bundle, as upstream's
  installer does.
- **No icon, no self-update:** the icon needs Xcode's `actool`, which the build
  lacks; source builds never check for updates (upstream's choice), so
  upgrades come through the pin.
- Turn off any other window manager first (AeroSpace, yabai, Amethyst).
  To stop it cleanly: `spaceman ctl pause`, wait for `"busy":false` in
  `spaceman ctl status`, then `spaceman ctl quit`.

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
- **Push**: a Nix `post-build-hook` uploads every path this Mac builds
  with `attic push cache-local:cache-local`. Paths cache.nixos.org already
  has are skipped (the cache's upstream key is `cache.nixos.org-1`), and
  substituted paths never reach the hook. It runs in the background and
  always exits 0, so a cache outage never stalls a build. Log:
  `/var/log/attic-post-build-push.log`.
- **Token**: `attic push` reads `~/.config/attic/push-token` through
  `token-file` in `~/.config/attic/config.toml`, and the hook does nothing
  until the file exists. Mint a token per Mac on emerald, then install it
  with the bootstrap playbook (or write the file with mode 0600 by hand).
  Pipe it from emerald so it is never printed:

  ```sh
  ssh emerald sudo atticd-atticadm make-token --sub <mac> --validity 1y \
    --pull cache-local --push cache-local |
    ssh <mac> 'umask 077; mkdir -p ~/.config/attic; cat > ~/.config/attic/push-token'
  ```

- **Why a root hook**: nix-daemon runs the hook as root. macOS Local
  Network privacy blocks Nix-built binaries running as the user from LAN
  addresses (`No route to host`), and never prompts for a bare CLI. On
  pyrite a Nix-built `curl` to the cache failed from a user agent and from
  a daemon with `UserName` set, and succeeded as root; `/usr/bin/curl` and
  anything started over SSH succeeded either way. `attic watch-store` was
  tried first and never picked up new store paths on macOS, even when run
  by hand.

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

A partition that will not mount read-only is imaged raw instead
(`<mac>-<part>-<stamp>.img.gz`, with an `.img.txt` manifest giving its
UUID, sha256 and the `dd` restore command). macOS refuses a read-only
mount of a FAT volume marked dirty, and the backup never repairs one.

On pyrite, OpenCore REL-105 boots from the NVMe EFI (`disk2s1`). Its FAT
is marked dirty, so it is backed up as a raw image. The USB stick
`EFI_HACK` (`disk5`) and `disk0s1` hold older copies of OpenCore. To tell
which copy booted, compare a setting that differs between them with the
running system: on 2026-12-12 only `disk2s1` had
`Kernel.Quirks.DisableIoMapper` false, and AppleVTD was loaded.

- **SECURITY**: `config.plist` holds the SMBIOS serials (MLB, ROM,
  SystemSerialNumber). Backups stay on the NAS with mode 0600, never in
  git.
- A new board needs its own `config.plist` (ACPI, kexts, quirks). The
  backup is a starting point for it, not a drop-in. `--tags efi_restore`
  writes an archive onto one partition only with an exact confirmation
  (`tasks/efi_restore.yml`), and backs that partition up first.

## Secrets

A migrated Mac gets the shared `workstation-user-secrets` vars in
`/run/secrets/vars/workstation-user-secrets/` (owned by its user, mode
0400). fnox seeds its store from them exactly as on the Linux workstations
(`modules/_hm/workstation-developer/fnox-seed-files.nix`), into
`fnox/clan-defaults.toml`. The secrets are installed at the start of
nix-darwin's `postActivation` as well, before Home Manager seeds fnox
(sops-nix itself installs them only after it). A Mac that has not joined the vars yet starts
with an empty store: use the bootstrap playbook (`--tags secrets`) or
`fnox set` by hand.

`gh` on the Macs is the repo's `modules/_packages/gh-fnox.nix`, which also
installs `bin/gh`, as on the Linux workstations; `ssh` and apps such as Heeler
run it without the interactive `gh` alias. fnox's own `gh-fnox` wrapper ships
only `bin/gh-fnox`, so `intel-workstation-home.nix` removes it from
`programs.fnox.wrappedCommands` (the two would clash on that path).
`checks.pyrite-darwin` asserts both.
