# darwin-bootstrap

Brings a freshly installed Intel hackintosh into the fleet: everything
nix-darwin cannot do for itself on a clean macOS. The configuration itself
lives in the flake (`modules/_darwin/intel-hackintosh.nix`); background in
[`docs/intel-macs.md`](../../docs/intel-macs.md).

| Tag | Does |
|---|---|
| (always) | Checks for an Intel Mac, installs the Command Line Tools headlessly, and allows passwordless sudo for the run (removed at the end, even on failure) |
| `hostname` | `scutil` ComputerName, HostName, LocalHostName |
| `ssh` | Enables Remote Login, creates `~/.ssh/id_ed25519`, copies its public key to `keys/<user>-<mac>.pub` in this checkout, and authorizes the fleet's operator keys |
| `nix` | Upstream Nix (`nix_version`, default 2.35.6; 2.34.9 crashes evaluating this flake on Intel) with the multi-user installer, checksum-verified |
| `repo` | Bare clone in `~/Projects/flakes/nix-clan-homelab` and the `main` worktree NH_FLAKE uses; fails early if the flake has no `darwinConfigurations.<mac>` |
| `switch` | Builds the system with the flake's nix-darwin pin, moves the installer's `/etc` files aside, then runs the first `darwin-rebuild switch` (Homebrew and all casks; Intel brews compile from source). Later runs skip it unless `-e switch_again=true` |
| `secrets` | The attic push token (`~/.config/attic/push-token`) and the fnox secrets the Linux homes have (GITHUB_TOKEN, API keys) |
| `efi_backup` | Archives every EFI partition holding OpenCore to the NAS, with a manifest (partition UUID, OpenCore and macOS versions) |
| `efi_restore` | Never by default; see `tasks/efi_restore.yml` |

## Before you start

1. Add the Mac to `inventory/hosts.nix` (`kind = "darwin"`,
   `system = "x86_64-darwin"`, address, `dhcpReservation`), merge it, and
   run `fleet-deploy --pair` for the reservation. A branch works too with
   `-e repo_ref=<branch>`.
2. On the Mac, sign in as the admin user and turn on Remote Login once
   (System Settings > General > Sharing), unless you run the playbook
   locally (below).
3. Mint its cache token on emerald (it is printed once; keep it in your
   password manager):

   ```sh
   ssh emerald sudo atticd-atticadm make-token --sub <mac> --validity 1y \
     --pull cache-local --push cache-local
   ```

## Run from phoenix (recommended)

```sh
cd ansible/darwin-bootstrap
nix shell nixpkgs#ansible nixpkgs#sshpass -c \
  fnox exec -c ~/.config/fnox/clan-defaults.toml -- ansible-playbook site.yml -i <mac-ip>, -u deepwatrcreatur -k -K \
  -e mac_name=<mac>
```

- `-k` and `-K` ask for the Mac's login password (SSH, then sudo); after
  the `ssh` tag your key is authorized and later runs need only `-K`.
- `fnox exec -c ~/.config/fnox/clan-defaults.toml --` (phoenix's complete
  set; the default config lacks some keys) hands phoenix's secrets (GITHUB_TOKEN, API keys) to the
  playbook through the environment; anything missing is prompted for with
  hidden input. Set `ATTIC_PUSH_TOKEN` for the cache token, or answer its
  prompt. `-e secrets_prompt=false` skips prompts.
- Rerun single steps with `--tags`, for example `--tags efi_backup`.
- Rehearse with `--check --diff`: read-only probes run, nothing changes
  (later steps that need Nix report it missing on a fresh Mac).

## Run on the Mac itself

With no other machine to hand, after `xcode-select --install`:

```sh
python3 -m venv /tmp/ansible && /tmp/ansible/bin/pip install ansible-core
git clone https://github.com/deepwatrcreatur/nix-clan-homelab /tmp/nch
cd /tmp/nch/ansible/darwin-bootstrap
/tmp/ansible/bin/ansible-playbook site.yml -i localhost, -c local -K -e mac_name=<mac>
```

The public key then lands in `/tmp/nch/keys/`; copy it into a real
checkout to commit it.

## After the run

1. Commit `keys/<user>-<mac>.pub`, add it to the authorized keys in
   `modules/clan.nix`, `modules/aspects/deepwatrcreatur.nix` and
   `modules/installer.nix` (as for pyrite), open a PR, and redeploy.
2. Add the public key to GitHub if the Mac should push over SSH.
3. Log in at the Mac once and mount each SMB share by hand with "Remember
   this password in my keychain" (docs/intel-macs.md#smb-shares), then
   rerun `--tags efi_backup` if the NAS was not mounted before.

## Safety

- Secrets never appear on a command line or in a file outside
  `~/.config/attic/push-token` (0600) and fnox's encrypted store; tasks
  that handle them are `no_log`.
- EFI backups contain the SMBIOS serials from `config.plist`: they go to
  the NAS with mode 0600, never into git.
- The temporary sudoers file is validated with `visudo` and removed in an
  `always` block.
