#!/usr/bin/env bash
# Tests scripts/dsm/plex-db-check.sh with a fake Plex data directory, a stub
# SQLite and a stub curl that records what it was sent.
set -euo pipefail
script=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

dbdir="$work/plex/Plug-in Support/Databases"
mkdir -p "$dbdir" "$work/bin"
cat >"$work/bin/sqlite" <<'EOF'
#!/bin/sh
cat "$SQLITE_RESULT"
EOF
cat >"$work/bin/curl" <<'EOF'
#!/bin/sh
{ cat; printf '%s\n' "$@"; } >"$CURL_LOG"
EOF
chmod +x "$work/bin/sqlite" "$work/bin/curl"
printf 'https://ntfy.example/secret-topic' >"$work/ntfy-url"

export PLEX_DATA="$work/plex" PLEX_SQLITE="$work/bin/sqlite" CURL="$work/bin/curl"
export NTFY_URL_FILE="$work/ntfy-url" SQLITE_RESULT="$work/sqlite-result" CURL_LOG="$work/curl.log"

run() {
  rm -f "$CURL_LOG"
  set +e
  sh "$script" >"$work/out" 2>&1
  status=$?
  set -e
}
fail() { echo "FAIL: $*" >&2; cat "$work/out" >&2; exit 1; }

# Healthy: fresh backup, quick_check ok, no alert.
touch "$dbdir/com.plexapp.plugins.library.db" "$dbdir/com.plexapp.plugins.library.db-2026-12-11"
echo ok >"$SQLITE_RESULT"
run
[ "$status" -eq 0 ] || fail "healthy library should pass"
[ ! -e "$CURL_LOG" ] || fail "healthy library should not alert"

# Stale backups: alert naming the newest backup.
touch -d '10 days ago' "$dbdir/com.plexapp.plugins.library.db-2026-12-11"
run
[ "$status" -eq 1 ] || fail "stale backup should fail"
grep -q 'no database backup in the last 4 days (newest: 2026-12-11)' "$CURL_LOG" || fail "stale alert text"
# SECURITY: the topic URL reaches curl as config on stdin, never as an argument.
grep -q '^url = "https://ntfy.example/secret-topic"$' "$CURL_LOG" || fail "url not on stdin"
[ "$(grep -c 'secret-topic' "$CURL_LOG")" -eq 1 ] || fail "url leaked into argv"

# Corruption: quick_check output is reported.
touch "$dbdir/com.plexapp.plugins.library.db-2026-12-11"
printf '*** in database main ***\nTree 79 page 153241: btreeInitPage() returns error code 11\n' >"$SQLITE_RESULT"
run
[ "$status" -eq 1 ] || fail "corrupt database should fail"
grep -q 'quick_check: \*\*\* in database main' "$CURL_LOG" || fail "corruption alert text"

# Missing database.
rm "$dbdir/com.plexapp.plugins.library.db"
run
[ "$status" -eq 1 ] || fail "missing database should fail"
grep -q 'library database missing' "$CURL_LOG" || fail "missing alert text"

# No URL file: still fails, says no alert was sent.
rm "$NTFY_URL_FILE"
run
[ "$status" -eq 1 ] || fail "no url should still fail"
grep -q 'no alert sent' "$work/out" || fail "no-url message"

echo "plex-db-check: all tests passed"
