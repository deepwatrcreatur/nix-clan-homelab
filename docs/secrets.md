# Secrets (clan vars)

Secrets are clan vars (sops backend). Each one is encrypted to the `admins`
group and to the machines whose config declares its generator, and to no one
else. Routers stay least-privilege by not including the aspects that declare
the vars they don't need.

Secrets used by commands that agents or the operator run (API keys, the
GitHub token) go through fnox instead; see
[fnox-survey.md](fnox-survey.md) for what still bypasses it.

## Moving a secret over from unified

The value comes from unified's agenix file, piped straight into the var, so it
never touches the disk unencrypted:

```sh
age -d -i ~/.ssh/id_ed25519 ../unified/secrets-agenix/<name>.age \
  | nix develop -c clan-admin vars set <any machine declaring it> <generator>/<file>
```

For a shared generator (`share = true`), set it once through any machine.
Every other machine that declares the generator gets it at its next
`clan vars fix`/deploy. `clan vars set` commits on its own, so review the
commit before pushing.

## Domains (bead nch-sny.11)

| Domain | Aspects | Vars | Status |
| --- | --- | --- | --- |
| cache/builder | `nix-cache-auth`, `remote-builder-client` | `nix-cache-auth/attic-token`, `nix-remote-builder/key` | Existing values are imported; Phoenix is a recipient for declared vars. The `cache.nix-ci.com` netrc was retired on 2026-12-19. Cache and builder keys remain off routers. |
| Synology CIFS | `synology-shares` | `synology-shares/credentials` | Imported from unified; Lattitude and Phoenix are recipients. Emerald remains admin-only. |
| user/operator | `console-password` (per clan host), `workstation-user-secrets`, `root-ssh-identity` | `console-password/{root,deepwatrcreatur}` (yescrypt hashes); 13 workstation credentials under `vars/shared/workstation-user-secrets`; stable root client key under `vars/shared/root-ssh-identity` | Values are encrypted Clan vars; Lattitude and Phoenix are recipients for their declared vars. No live host has read the workstation credentials. Root SSH identity is preserved for Phoenix, with no Clan vars delivered yet. Workstation credential delivery and state preservation remain in `nch-sny.37.7`. |
| homeserver services | | | todo |
| router services | `router-role`, `router-secrets`, `console-password` | router service vars plus per-machine health-check URLs | Clan vars and source aspects are in place for the VRRP pair. No Clan vars have been deployed to the live routers; retain Unified's agenix files until each router host migration is complete. |

An agenix file is deleted from unified only once every host that used it
reads the secret from vars.

### Workstation user credentials

The operator's home uses Clan vars. The opt-in
`workstation-user-secrets` aspect declares a shared generator with files
owned by `deepwatrcreatur` and mode `0400`. It also exposes the GitHub token
at the path expected by `gh-fnox`. Enable the aspect only on a workstation
selected for the migration or its coordinated verification.

Imported values are stored under `vars/shared/workstation-user-secrets`.
Lattitude and Phoenix declare this aspect, and both machine keys are
recipients for these encrypted vars. No live machine has read them. Emerald
remains admin-only. Live verification on each host still needs the
maintainer's coordination and covers credential delivery and preservation of
existing application state.

The GPG private key remains in the operator's cloud backup for optional
recovery. Technitium router automation creates its own API token from the
separate bootstrap password. Bitwarden establishes a fresh unlock session.
These three legacy files are outside the required import.

On activation, the workstation aspect seeds missing Atuin, Bitwarden,
Gemini OAuth and rclone state as owner-only files. Existing application
state takes precedence, including changes made after the first activation.
All workstation API keys are provisioned as user-owned files under
`WORKSTATION_CREDENTIALS_DIRECTORY` and seeded into the fnox store; the
`claude-fnox` and `gemini-fnox` wrappers read `ANTHROPIC_API_KEY` and
`GEMINI_API_KEY` from fnox rather than reading credential files directly.
`claude-fnox` runs the pinned, read-only `llm-agents` build, because it hands
over an API key. Plain `claude` still runs the self-updating npm copy in
`~/.npm-global/bin/claude`, so the two versions can differ. Any process running
as the user can replace that copy; set `programs.fnox.claudeFromNpm = true` to
accept this and use it for `claude-fnox` too. This closes one way for a
tampered binary to persist. It does not protect the fnox store itself, whose
key the same user can read.
The generated fnox defaults use a separate file so an existing writable
config stays in place.

The fnox store uses the workstation account's `~/.ssh/id_ed25519` key as its
age identity. Home Manager derives the matching recipient at activation, so
each workstation has its own decrypting identity. It seeds the nine declared
API keys (including `DEEPSEEK_API_KEY` and `OPENAI_API_KEY` from upstream
`fnox-flake` defaults) from `WORKSTATION_CREDENTIALS_DIRECTORY` (with no
unified-only `~/.local/share/agenix-user-secrets` fallback). Changed source
files refresh the encrypted fnox value on the next activation. `fnox-check`
reports missing or differing values by secret name only; it never prints a
value or hash. The generated config is exposed as `FNOX_CONFIG`; callers
using fnox 1.19.0 must pass it explicitly with `fnox -c "$FNOX_CONFIG" ...`
(including `fnox exec` launchers).

The workstation developer aspect enables `git-credential-fnox` for GitHub
HTTPS. Git reads `GITHUB_TOKEN` directly from fnox; the helper is configured
only on homes that include this aspect and seed the token. Live HTTPS push
authentication without any token-file fallback was verified on `emerald`
(`nch-a67.3`).

### cache/builder notes

- The `cache.nix-ci.com` substituter, its `nix-ci:` key and the
  `nix-cache-auth/netrc` var were retired on 2026-12-19 (ADR 0002 step 3,
  [outcome](decisions/0002-self-hosted-ci.md#outcome)); the separate
  `nix-ci-cache-auth` aspect went with them.
- The `nix-cache-auth` aspect declares the Attic client token for hosts that
  explicitly include it. Router-class hosts must not include it: routers hold
  no cache credential. They retain the local Attic and public substituters.
- The `nix-cache-auth` flake check runs on the exported NixOS configurations.
  It requires the public-cache fallback and the `attic-token` file, fails if
  any host still advertises `nix-ci.com` or trusts a `nix-ci:` key, and fails
  if a router-role host declares the generator.
- attic's `cache-local` answers unauthenticated reads on the LAN, so pulls
  need no credential. The token only gates pushes (the post-build push hook
  has not been ported yet). Never put it in netrc: the attic substituters are
  plain HTTP, and Nix would send it in clear.
- emerald has no clan host certificate yet, so builder trust pins its host
  key (`keys/emerald-host-ed25519.pub`).

### SNMP poll community (switches and Synology)

- `router-snmp-poll-community` (`vars/shared/router-snmp-poll-community/value`,
  `mode = "0400"`, declared on primary/VRRP routers) holds the read-only SNMP
  v2c community that `elitedesk`'s `prometheus-snmp-exporter` sends to the
  five managed switches (`snmp-switches`) and Synology DSM (`snmp-synology`).
  It is separate from `router-snmp-community`, which secures the routers' own
  `snmpd` daemon.
- At service start, `prometheus-snmp-exporter` receives the file through
  systemd `LoadCredential` and renders `/run/prometheus-snmp-exporter/auth.yml`
  (`auths.homelab_v2`) via stdin so the community never enters `/nix/store` or
  process `argv`.
- **Provisioning and rotation:** updating the Clan var alone does **not**
  reconfigure the switches or DSM; changing the var first breaks all six
  scrapes. Rotate in this order:
  1. Add the new read-only SNMP v2c community on each polled switch
     (`sw-main`, `sw-cisco-sg300-52p`, `sw-hp-2910al-48g-poe`,
     `sw-yuanley-ys100-0008ms`, `sw-linksys-srw224p`) and save startup config;
     update Synology DSM (Control Panel > Terminal & SNMP > SNMP). Keep the
     previous community enabled temporarily on devices that allow multiple
     entries.
  2. Set the Clan var via stdin (never pass the secret on the command line):
     `nix develop -c clan-admin vars set elitedesk router-snmp-poll-community/value`
  3. Deploy the primary router (`nix develop -c fleet-deploy elitedesk`) and
     confirm `up{job=~"snmp-(switches|synology)"} == 1` for all six targets.
  4. Remove the old community from any switch that still had both enabled and
     save startup config again.
