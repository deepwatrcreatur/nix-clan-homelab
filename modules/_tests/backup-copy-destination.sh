#!/usr/bin/env bash
set -euo pipefail
guard="$1"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/storage" "$tmp/bin"

# Real mount-table test: a writable ordinary directory must not pass, and
# no subsequent repository initialization may execute.
command -v require-synology-mount >/dev/null
findmnt --target "$tmp/storage" >/dev/null
if require-synology-mount "$tmp/storage" //nas/storage && mkdir "$tmp/storage/repo"; then
  echo "Guard incorrectly accepted local storage" >&2
  exit 1
fi
test ! -e "$tmp/storage/repo"

# A controlled mount-table fixture tests the exact source/type/path and
# lookup failure without requiring a real NAS or privileged test mounts.
# WHY: /usr/bin/env is not guaranteed inside the Nix build sandbox.
# Use the same Bash interpreter which is executing this test.
printf '#!%s\n' "$BASH" > "$tmp/bin/findmnt"
cat >> "$tmp/bin/findmnt" <<'SCRIPT'
[[ "$*" == "--kernel --first-only --direction backward --noheadings --raw --target /storage --output TARGET,SOURCE,FSTYPE" ]] || exit 2
printf '%s\n' "$MOUNT_RESULT"
exit "$MOUNT_STATUS"
SCRIPT
chmod +x "$tmp/bin/findmnt"
export PATH="$tmp/bin:$PATH"
export MOUNT_STATUS=0
export MOUNT_RESULT="/storage //nas/storage cifs"
bash -euo pipefail "$guard" /storage //nas/storage

for result in \
  "/storage systemd-1 autofs" \
  "/storage //other/storage cifs" \
  "/storage //nas/cloud cifs" \
  "/storage //nas/storage ext4" \
  "/ //nas/storage cifs" \
  ""; do
  export MOUNT_RESULT="$result"
  if bash -euo pipefail "$guard" /storage //nas/storage; then
    echo "Guard incorrectly accepted fixture: $result" >&2
    exit 1
  fi
done

export MOUNT_RESULT="/storage //nas/storage cifs"
export MOUNT_STATUS=1
if bash -euo pipefail "$guard" /storage //nas/storage; then
  echo "Guard ignored failed mount lookup" >&2
  exit 1
fi
