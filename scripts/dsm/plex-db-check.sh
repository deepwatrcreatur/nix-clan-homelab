#!/bin/sh
# Daily Plex library check on the DSM VM (docs/synology-plex.md).
#
# Plex backs its database up every three days and silently skips the backup
# when the database fails its own integrity check, so a corrupt library goes
# unnoticed until Plex restarts and refuses to start (Dec 2026, nch-sny.94).
# This posts to the router alert ntfy topic when the newest backup is older
# than MAX_AGE_DAYS or when SQLite's quick_check finds damage. Run it as root
# from DSM's Task Scheduler.
set -u

PLEX_DATA=${PLEX_DATA:-"/volume1/PlexMediaServer/AppData/Plex Media Server"}
PLEX_SQLITE=${PLEX_SQLITE:-"/volume1/@appstore/PlexMediaServer/Plex SQLite"}
# SECURITY: the topic URL is the alert channel's only secret; it stays in a
# mode-0600 file beside this script and reaches curl on stdin, not argv.
NTFY_URL_FILE=${NTFY_URL_FILE:-"$(dirname "$0")/ntfy-url"}
MAX_AGE_DAYS=${MAX_AGE_DAYS:-4}
CURL=${CURL:-curl}

db_dir="$PLEX_DATA/Plug-in Support/Databases"
db="$db_dir/com.plexapp.plugins.library.db"
problems=""

add_problem() {
  problems="${problems}${problems:+; }$1"
}

if [ ! -f "$db" ]; then
  add_problem "library database missing ($db)"
else
  # WHY: -mtime -N is "modified less than N days ago"; Plex names backups
  # com.plexapp.plugins.library.db-YYYY-MM-DD.
  recent=$(find "$db_dir" -maxdepth 1 -name 'com.plexapp.plugins.library.db-20*' -mtime "-$MAX_AGE_DAYS" | wc -l)
  if [ "$recent" -eq 0 ]; then
    newest=$(find "$db_dir" -maxdepth 1 -name 'com.plexapp.plugins.library.db-20*' | sort | tail -n 1)
    add_problem "no database backup in the last $MAX_AGE_DAYS days (newest: ${newest##*.db-})"
  fi
  # GOTCHA: Plex's own SQLite build; quick_check only reads, so it is safe
  # while Plex runs.
  result=$("$PLEX_SQLITE" -readonly "$db" "PRAGMA quick_check;" 2>&1 | head -n 3)
  if [ "$result" != "ok" ]; then
    add_problem "quick_check: $(printf '%s' "$result" | tr '\n' ' ')"
  fi
fi

if [ -z "$problems" ]; then
  echo "plex-db-check: ok"
  exit 0
fi

echo "plex-db-check: $problems" >&2
if [ -r "$NTFY_URL_FILE" ]; then
  printf 'url = "%s"\n' "$(cat "$NTFY_URL_FILE")" |
    "$CURL" -fsS -m 20 -K - -H "Title: Plex library check failed on synology-dsm" -H "Priority: high" \
      -d "$problems. See docs/synology-plex.md in nix-clan-homelab." >/dev/null
else
  echo "plex-db-check: cannot read $NTFY_URL_FILE; no alert sent" >&2
fi
exit 1
