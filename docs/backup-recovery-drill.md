# Backup destination and independent offsite recovery drill

See [disaster recovery](disaster-recovery.md#second-copies). The first Synology
copy and restore have already been reported successful. These are additional
failure-mode and disaster-recovery checks, not a reason to delay the MEGA copy.

## Synology: fail rather than write a local copy

Emerald's `/storage` is normally a CIFS automount. If the automount is absent,
the underlying writable directory is still there. The Synology Restic service
must attempt `storage.mount` and verify its live filesystem type, mountpoint
and configured source before staging or initializing a repository.
A missing/wrong mount fails the service rather than reporting success.

- In CI: `nix build .#checks.x86_64-linux.backup-copy-destination` tests a real
  ordinary directory and simulated mount results, and asserts the guard runs
  first in Emerald's generated Restic pre-start script.
- At the next approved Emerald deployment, inspect
  `nix develop -c fleet-deploy --diff emerald`. After switching, check
  `systemctl cat restic-backups-synology.service` locally (do not post secret
  material) and `findmnt -T /storage -o TARGET,SOURCE,FSTYPE`. Confirm the
  source matches the configured share and that the next scheduled backup
  succeeds to that share. No need to rerun the already-successful first
  restore just for this check.
- For a stronger failure drill, use an isolated VM/disposable service with
  the same guard, a writable local destination and no valid CIFS mount. The
  service must fail, create no local repository/config, and emit an actionable
  failed-unit alert (or demonstrably stale backup freshness signal). Also
  verify the correct mount passes. Do not stop the production automount or
  NAS solely for this test.

This protects against a missing/wrong mount at backup startup. It is not a
claim of immunity to all mid-job network or mount failures; inspect the job
result and snapshot freshness after any such incident.

## MEGA: recover without Emerald or running Authentik

After the first successful MEGA upload, select a recovery workstation other
than Emerald with adequate encrypted scratch space. Use current operator
escrow and a checkout of the configuration at a revision containing the
MEGA vars. A disaster may take Emerald, Quartz and its identity provider,
and local DNS down together. Do not use a running on-prem Authentik login,
Emerald's Restic wrapper, a cached local Borg repo, or a backup on the NAS
as a prerequisite. The offsite endpoint, Git checkout and escrow must be
reachable separately. If any necessary credential is inaccessible without
the lost systems, record that as a drill failure; do not regenerate it.

Use compatible Restic, Borg 1.x, and PostgreSQL client tools (the fleet's
pinned Nixpkgs) on the recovery workstation. Have a compatible disconnected
Authentik clone and a scratch volume ready for the application test. Treat
the extracted database and secret key as sensitive. Never paste keys,
dumps, environment files, or raw logs into chat or the repository.

### 1. Retrieve credentials and select a snapshot

From the configuration checkout, use `clan-admin` with the escrowed operator
key (see [key escrow](disaster-recovery.md#admin--age-key-escrow-locations-only--never-commit-keys)).
Run in a private, non-traced shell; set `RECOVERY_SCRATCH` to an existing
encrypted scratch volume. These commands write credentials only to the
operator's private scratch directory, not to the checkout.

```bash
set +x
set -eu
umask 077
: "${RECOVERY_SCRATCH:?Set RECOVERY_SCRATCH to encrypted scratch storage}"
work="$(mktemp -d "$RECOVERY_SCRATCH/authentik-recovery.XXXXXXXX")"
mkdir "$work/creds" "$work/restored" "$work/extract" "$work/borg-state"

nix develop -c clan-admin vars get emerald backup-mega/repository > "$work/creds/endpoint"
nix develop -c clan-admin vars get emerald backup-mega/env > "$work/creds/mega-env"
nix develop -c clan-admin vars get emerald backup-copies/password > "$work/creds/restic-pass"
nix develop -c clan-admin vars get authentik-host borgbackup/borgbackup.repokey > "$work/creds/borg-pass"
for file in endpoint mega-env restic-pass borg-pass; do
  test -s "$work/creds/$file"
done

# Do not accidentally use a previously configured repository or credentials.
unset RESTIC_REPOSITORY RESTIC_PASSWORD RESTIC_PASSWORD_COMMAND
unset AWS_DEFAULT_REGION AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
export RESTIC_CACHE_DIR="$work/restic-cache"
export RESTIC_REPOSITORY_FILE="$work/creds/endpoint"
export RESTIC_PASSWORD_FILE="$work/creds/restic-pass"
# Read only the three expected assignments, without sourcing executable text.
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    AWS_DEFAULT_REGION=*|AWS_ACCESS_KEY_ID=*|AWS_SECRET_ACCESS_KEY=*) export "$line" ;;
    *) echo "Unexpected MEGA environment entry" >&2; exit 1 ;;
  esac
done < "$work/creds/mega-env"
: "${AWS_DEFAULT_REGION:?Missing MEGA region}"
: "${AWS_ACCESS_KEY_ID:?Missing MEGA access key ID}"
: "${AWS_SECRET_ACCESS_KEY:?Missing MEGA secret key}"
restic snapshots
```

Choose an exact successful snapshot ID containing
`/var/lib/borgbackup-copy-mega/authentik-host`. Do not use `latest` without
inspecting its timestamp and paths. Keep other backups/retention jobs
undisturbed; no remote init, forget, prune, repair or unlock in this drill.

### 2. Retrieve the Borg repository and open it with the client key

```bash
read -r -p "Exact Restic snapshot ID: " snapshot
test -n "$snapshot"
path=/var/lib/borgbackup-copy-mega/authentik-host
restic ls "$snapshot" "$path"
restic restore "$snapshot" --include "$path" --target "$work/restored"
repo="$work/restored$path"
test -s "$repo/config"

# Clear MEGA credentials from this shell once the download is done.
unset AWS_DEFAULT_REGION AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
unset RESTIC_REPOSITORY_FILE RESTIC_PASSWORD_FILE RESTIC_CACHE_DIR

unset BORG_PASSPHRASE BORG_KEY_FILE
export BORG_BASE_DIR="$work/borg-state"
export BORG_PASSCOMMAND="cat '$work/creds/borg-pass'"
# Operate solely on the downloaded copy; never on the production repo.
borg check --verify-data "$repo"
borg list "$repo"
read -r -p "Exact Authentik Borg archive name: " archive
test -n "$archive"
(
  cd "$work/extract"
  borg extract "$repo::$archive" \
    var/backup/postgres/authentik var/lib/authentik/secrets var/lib/authentik/media
)
unset BORG_PASSCOMMAND BORG_BASE_DIR
test -s "$work/extract/var/backup/postgres/authentik/pg-dump"
test -s "$work/extract/var/lib/authentik/secrets/secret-key"
test -d "$work/extract/var/lib/authentik/media"
pg_restore --list "$work/extract/var/backup/postgres/authentik/pg-dump" > /dev/null
```

The downloaded Borg repo, archive extraction and dump catalogue are
necessary checks, not proof Authentik can serve users.

### 3. Prove application-level recovery

Power up only a **disconnected, disposable** clone (no production
IP/MAC, ingress, worker jobs, email or webhook egress; use its console).
Restore the downloaded dump and matching secret key and media from
the *same* archive using the fleet's Authentik restore procedure.
The Clan PostgreSQL post-restore hook drops/recreates the database;
never execute it on the live host during this drill. Take a clone snapshot
before restoring and use the matching Authentik/PostgreSQL versions.

Confirm the database imports, both Authentik services are healthy,
expected application/user counts and media are present, and a local
test login works on the clone using an authorized test account. Do not
send production notifications, enrol devices, or change public DNS.
If any step is missing, distinguish repository-level success from
application recovery.

Record snapshot ID/time, Borg archive ID/name/time, elapsed time to
download, extract and verified app recovery, and pass/fail of each gate.
Record how escrow was accessed independently, not its contents. Keep
only the minimal non-sensitive report; tear down the clone and remove
the private scratch credentials and extracted state when no longer
needed, in accordance with the encrypted scratch volume's cleanup policy.

A missing mount test or successful MEGA restore does not prove protection
against malicious deletion by a privileged Emerald user; the current
offsite retention design is a separate risk.
