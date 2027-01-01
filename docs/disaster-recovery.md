# Disaster recovery & backups

Fleet backups use `clan-core`'s built-in `borgbackup` clanService (`modules/clan.nix`)
with per-service `clan.core.state` declarations (bead `nch-a9a.1`). No bespoke
backup wrapper is maintained locally ([decision 0003](decisions/0003-upstream-first.md)).

## Architecture

- **Service instance:** `flake.clan.inventory.instances.borgbackup` in `modules/clan.nix`.
- **Encryption & credentials:** each client machine generates its own
  `borgbackup` Clan var (`borgbackup.ssh`, `borgbackup.ssh.pub`,
  `borgbackup.repokey`) encrypted to the `admins` group and that machine.
  Archives use Borg `repokey` encryption with `auto,zstd` compression and daily
  scheduled runs (`01:00:00`) with retention `within = 1d`, `daily = 7`,
  `weekly = 4`.
- **Destinations:**
  - **LAN server (`emerald`):** `borg@emerald.deepwatercreature.com:/var/lib/borgbackup/<machine>`,
    configured via `roles.server.machines.emerald` in `modules/clan.nix`.
  - **Second copies (Synology, and MEGA S4 offsite):** see below.

### Second copies

`modules/aspects/backup-copies.nix` copies emerald's Borg repositories to
`/storage/backups/homelab-restic` on the Synology at 03:30 and to a MEGA S4
bucket at 04:30, with nixpkgs' `services.restic`. Each repository is first copied under its own lock to
`/var/lib/borgbackup-copy`, so a copy is never half written. It keeps 14 daily, 8 weekly and 6 monthly versions and
re-reads 5% of the stored data each night. A failed copy raises
`SystemdUnitFailed`.

MEGA S4 keeps no old object versions, so anyone with root on emerald could
delete both copies. MEGA sees only encrypted data.

If emerald's disk is lost, get the Borg repositories back first, then restore a
machine as usual:

```sh
# On emerald, or any machine with restic and the share mounted:
sudo restic-synology snapshots
sudo restic-synology restore latest --target /var/tmp/restored
```

Use `restic-mega` for the offsite copy. Without emerald, its address and keys
come from `clan-admin vars get emerald backup-mega/repository` and
`backup-mega/env`.

`restic-synology` exists only on emerald. Elsewhere, use `restic -r <path>`; the
password comes from
`nix develop -c clan-admin vars get emerald backup-copies/password`, which needs
an operator key from Bitwarden and this repository.

## State coverage (`clan.core.state`)

| Host / role | State name | Folders | Hooks / notes | Status |
| --- | --- | --- | --- | --- |
| `router-role` (`elitedesk`, `router`) | `technitium` | `/var/lib/technitium-dns-server` | Stops/starts `technitium-dns-server.service` around restore | Configured |
| `router-role` (`elitedesk`, `router`) | `kea` | `/var/lib/kea` | Stops/starts `kea-dhcp4-server.service` around restore | Configured |
| `router-role` (`elitedesk`, `router`) | `router-grafana` | `/var/log/router/grafana` | Stops/starts `grafana.service` around restore | Configured |
| `authentik-host` | `authentik` | `/var/backup/postgres/authentik` | PostgreSQL dump by Clan's `postgresql` helper; stops both Authentik containers around restore | Configured |
| `authentik-host` | `authentik-files` | `/var/lib/authentik/{secrets,media}` | The secret key exists only here; restore it together with the database | Configured |
| `podman` | `nightscout`, `graylog` | `/var/backup/containers/<name>` | `mongodump`. Graylog's settings only, not its log messages | Configured |
| `podman` | `paperless` | `/var/backup/containers/paperless` | `pg_dump` and a copy of `data` and `media` in one pause of `paperless-ngx` | Configured |
| `podman` | `homeassistant`, `netalertx`, `plex`, `scrypted` | `/var/backup/containers/<name>` | Copy of the app's files | Configured |

### Container state

`modules/_nixos/container-backup.nix` builds the entries for `podman`. Borg
never reads the live directories: a database copied while it is being written
may not open again, and Borg fails the job when a file changes under it. Each
app's state goes to `/var/backup/containers/<name>` first:

- **Databases with a dump tool** are dumped by the tool in their own container.
- **Everything else** (SQLite, LevelDB, plain files) is copied while the
  container is paused. The copy is a btrfs reflink, so the pause lasts well
  under a second.

If one step fails, nothing is uploaded that night, the job fails and
`SystemdUnitFailed` alerts. `checks.borgbackup-restore` fails when a new
container on `podman` has neither a state entry nor a place on its list of
stateless containers.

Restore one app with `--service`, for example Home Assistant:

```sh
nix develop -c clan-admin backups restore podman borgbackup "<archive-name>" --service homeassistant
```

### Router log disk

On `elitedesk`, the XFS disk at `/var/log/router` holds Prometheus and Grafana.
Its `ulogd`, `suricata` and `evebox` directories bind to `/var/log/ulogd`,
`/var/log/suricata` and `/var/lib/evebox`, respectively. Manual standbys use
only the ulogd bind mount. This keeps log growth off the root filesystem
where Kea writes leases. Logrotate rotates the flow log daily or when it
exceeds 500M at a rotation check, keeping seven rotations. EveBox retains
seven days of events with a 10GB size limit.

Before the first switch, verify the disk is mounted, stop the writers and
move any data to preserve to the corresponding directories on that disk.
Bind mounts hide existing files without freeing space on `/`. After switching,
verify each mount with `findmnt -T` and check free space with `df -h /`.
The disk uses `nofail`, so a successful boot alone does not verify storage.

## Admin & age key escrow (locations only — never commit keys)

Clan vars are encrypted with `sops` to the `admins` group (`sops/groups/admins`)
and each target machine's host key. Unlocking or regenerating vars after losing
every workstation requires at least one of the two operator SSH private keys
whose public keys live in `keys/`:

1. **`deepwatrcreatur-phoenix`** (`keys/deepwatrcreatur-phoenix.pub`):
   - Primary workstation key at `~/.ssh/id_ed25519` on `phoenix`.
   - Escrowed in the operator's Bitwarden vault (master password + 2FA recovery
     code stored offline).
2. **`deepwatrcreatur-stable`** (`keys/deepwatrcreatur-stable.pub`):
   - Cross-host operator key shared across workstations (`emerald`, `lattitude`).
   - Escrowed in the operator's Bitwarden vault and offline cloud backup
     alongside the GPG recovery key (see [`docs/secrets.md`](secrets.md)).

`clan-admin` (from `nix develop`) converts the active SSH key to an age identity
in memory via `ssh-to-age -private-key`; no plaintext age key file is written to
disk.

## Routine backup operations

Run from the repo root inside `nix develop`:

```sh
# Generate borgbackup SSH + repokey vars for newly added clients
nix develop -c clan-admin vars generate <machine>

# Trigger an immediate backup
nix develop -c clan-admin backups create <machine>

# List available archives
nix develop -c clan-admin backups list <machine>

# Restore a specific archive (runs preRestoreScript -> borg extract -> postRestoreScript)
nix develop -c clan-admin backups restore <machine> borgbackup "<archive-name>"
```

## Rebuilding a host from nothing

1. **Recover operator key (if needed):** retrieve `deepwatrcreatur-phoenix` or
   `deepwatrcreatur-stable` from Bitwarden to `~/.ssh/id_ed25519` (`chmod 600`).
2. **Clone this repository** and verify `clan-admin` can decrypt vars:
   ```sh
   nix develop -c clan-admin vars list <machine>
   ```
3. **Boot the target host** from the custom installer ISO
   (`nix build .#installer-<machine>` or generic NixOS ISO with operator SSH
   key authorized).
4. **Install NixOS with Clan** (formats disks via Disko, installs system, and
   pushes encrypted Clan vars including the machine's `borgbackup` SSH key and
   `repokey`):
   ```sh
   nix develop -c clan-admin machines install <machine> --target-host root@<installer-ip>
   ```
5. **Restore stateful service data** from `emerald` (or offsite):
   ```sh
   nix develop -c clan-admin backups list <machine>
   nix develop -c clan-admin backups restore <machine> borgbackup "<archive-name>"
   ```
6. **Verify health:**
   ```sh
   nix develop -c fleet-status <machine>
   ```
   Confirm no failed systemd units and verify service-specific health
   (e.g. DNS queries on routers, DHCP leases, Grafana dashboards).

For the mount-failure and offsite restore acceptance tests, see
[Backup destination and independent recovery drill](backup-recovery-drill.md).
