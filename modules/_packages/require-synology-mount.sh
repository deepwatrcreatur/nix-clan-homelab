# Called before Restic creates or writes a repository.
if [[ $# != 2 ]]; then
  echo "usage: require-synology-mount MOUNTPOINT EXPECTED_SOURCE" >&2
  exit 2
fi
mountpoint="$1"
expected="$2"

# Check the topmost live kernel mount, not fstab or an autofs placeholder.
if ! actual="$(findmnt --kernel --first-only --direction backward --noheadings --raw \
    --target "$mountpoint" --output TARGET,SOURCE,FSTYPE)" ||
  [[ "$actual" != "$mountpoint $expected cifs" ]]; then
  echo "Refusing Synology backup: $mountpoint is not mounted from the configured CIFS share." >&2
  exit 1
fi
