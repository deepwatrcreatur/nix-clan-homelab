#!/usr/bin/env bash
# Regression test for the EFI backup in ansible/darwin-bootstrap: a partition
# that will not mount read-only (pyrite's boot EFI, whose FAT was dirty) must
# be imaged raw, and the run must still archive the mountable one after it.
# Usage: darwin-efi-backup-test.sh <darwin-bootstrap dir> <test playbook>
set -euo pipefail
src=$1 playbook=$2
FAKE=$(mktemp -d)
EFI_BASH=$(command -v bash)
export FAKE EFI_BASH USER=${USER:-$(id -un)}
mkdir -p "$FAKE/bin" "$FAKE/dev" "$FAKE/nas" "$FAKE/stage" "$FAKE/state" \
  "$FAKE/vol/disk2s1/EFI/OC" "$FAKE/work"
echo "opencore-binary" >"$FAKE/vol/disk2s1/EFI/OC/OpenCore.efi"
head -c 65536 /dev/urandom >"$FAKE/dev/rdisk1s1"

cat >"$FAKE/bin/diskutil" <<'SH'
#!/usr/bin/env bash
case "$1" in
  list)
    echo "   1:                        EFI EFI                     209.7 MB   disk1s1"
    echo "   1:                        EFI EFI                     209.7 MB   disk2s1" ;;
  info)
    echo "   Volume Name:               EFI"
    echo "   Disk / Partition UUID:     UUID-$2"
    [ -e "$FAKE/state/$2" ] && echo "   Mount Point:               $FAKE/vol/$2"
    exit 0 ;;
  mount)
    part=$3
    if [ "$part" = disk1s1 ]; then echo "Volume on $part failed to mount"; exit 1; fi
    touch "$FAKE/state/$part"; echo "Volume EFI on $part mounted" ;;
  unmount) rm -f "$FAKE/state/$2" ;;
esac
SH
cat >"$FAKE/bin/mount" <<'SH'
#!/usr/bin/env bash
echo "/dev/root on / (ext4, local)"
SH
cat >"$FAKE/bin/nvram" <<'SH'
#!/usr/bin/env bash
echo "4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:opencore-version	REL-TEST"
SH
cat >"$FAKE/bin/shasum" <<'SH'
#!/usr/bin/env bash
shift 2; exec sha256sum "$@"
SH
# GOTCHA: macOS dd spells megabytes "1m"; GNU dd wants "1M".
cat >"$FAKE/bin/dd" <<SH
#!/usr/bin/env bash
exec $(command -v dd) "\${@/bs=1m/bs=1M}"
SH
cat >"$FAKE/bin/sw_vers" <<'SH'
#!/usr/bin/env bash
echo "ProductVersion: 26.0"
SH
# GOTCHA: the Nix build sandbox has no /usr/bin/env.
sed -i "1s|.*|#!$EFI_BASH|" "$FAKE/bin/"*
chmod +x "$FAKE/bin/"*
export PATH="$FAKE/bin:$PATH"

cp -r "$src" "$FAKE/work/darwin-bootstrap"
chmod -R u+w "$FAKE/work"
cp "$playbook" "$FAKE/work/test.yml"
ansible-playbook -i localhost, -e ansible_become=false "$FAKE/work/test.yml"

out=$FAKE/nas/backups/opencore/testmac
ls -la "$out"
fail() { echo "FAIL: $*" >&2; exit 1; }
img=$(ls "$out"/opencore-testmac-disk1s1-*.img.gz 2>/dev/null) || fail "disk1s1 was not imaged"
gunzip -c "$img" | cmp -s - "$FAKE/dev/rdisk1s1" || fail "disk1s1 image differs from the device"
grep -q "image sha256: $(sha256sum "$img" | cut -d' ' -f1)" "$out"/opencore-testmac-disk1s1-*.img.txt ||
  fail "disk1s1 manifest lacks the image sha256"
tgz=$(ls "$out"/opencore-testmac-disk2s1-*.tar.gz 2>/dev/null) || fail "disk2s1 was not archived after disk1s1"
tar -tzf "$tgz" | grep -qx 'EFI/OC/OpenCore.efi' || fail "disk2s1 archive lacks EFI/OC/OpenCore.efi"
[ -s "$(ls "$out"/opencore-testmac-disk2s1-*.txt)" ] || fail "disk2s1 manifest is empty"
[ -z "$(ls "$FAKE/state")" ] || fail "a partition was left mounted"
[ -z "$(ls "$FAKE/stage")" ] || fail "staged files were left behind"
echo "darwin-efi-backup: ok"
