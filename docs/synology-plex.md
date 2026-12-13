# Plex on the Synology DSM VM

Plex Media Server runs as a DSM package on `synology-dsm` (VM 210 on
pve-rog). Its library database lives at
`/volume1/PlexMediaServer/AppData/Plex Media Server/Plug-in Support/Databases/com.plexapp.plugins.library.db`.

On the LAN and the tailnet, `https://plex.deepwatercreature.com` reaches it
through the router's Caddy (the name is a router service alias, like
`synology`). Remote Plex clients connect directly: the router forwards WAN TCP
32400 to the VM. The name exists only in the homelab's DNS, so a browser using
its own secure DNS (DoH) or a VPN's resolver won't find it.

## What went wrong in December 2026

- Plex backs the database up every three days, in its overnight maintenance
  window. It skips the backup when the database fails Plex's own integrity
  check. The last good backup was 2026-11-12, so the database was damaged
  between Nov 12 and Nov 15.
- The likely cause is an unclean stop: pve-rog's journal simply ends on
  2026-10-16 and 2026-11-19 (no shutdown), consistent with a power loss or a
  hard hang while DSM was writing.
- Plex kept running on the damaged file until pve-rog rebooted for a kernel
  update on 2026-12-08. At startup Plex ran a cleanup query that hit the
  damaged pages (`database disk image is malformed`, then `Unable to set up
  server`) and stayed down until 2026-12-12, with nothing alerting.

## Alerts

- **PlexDown** (routers' Prometheus, `modules/_nixos/router-primary-edge.nix`):
  the blackbox exporter probes `http://<dsm>:32400/identity`, which answers
  without a token, and alerts through ntfy after 10 minutes without an
  answer.
- **Plex library check** (`scripts/dsm/plex-db-check.sh`, run daily on DSM):
  posts to the same ntfy topic when the newest database backup is more than
  4 days old, or when SQLite's `quick_check` reports damage. A stale backup
  is the earliest sign: it would have alerted around Nov 16 instead of four
  days after Plex went down.

`checks.plex-db-check` runs the script's tests and asserts the router's
blackbox config keeps the ICMP module the access-point probes use.

### Installing the library check on DSM

1. Copy the script and the alert URL into the operator's home (the URL is
   the router `router-ntfy-url` var; never print it):

   ```sh
   ssh dsm 'mkdir -p ~/plex-db-check && chmod 700 ~/plex-db-check'
   scp -O scripts/dsm/plex-db-check.sh dsm:plex-db-check/
   nix develop -c clan-admin vars get elitedesk router-ntfy-url/value \
     | ssh dsm 'umask 077 && cat > ~/plex-db-check/ntfy-url'
   ```

2. In DSM, Control Panel → Task Scheduler → Create → Scheduled Task →
   User-defined script. User `root`; daily at 07:00 (after Plex's
   maintenance window); command:

   ```sh
   sh /volume1/homes/deepwatrcreatur/plex-db-check/plex-db-check.sh
   ```

   Run it once from Task Scheduler to confirm.

## Repairing a damaged library database

Plex must be stopped (`sudo synopkg stop PlexMediaServer`). Work on a copy;
keep the damaged original.

```sh
D="/volume1/PlexMediaServer/AppData/Plex Media Server/Plug-in Support/Databases"
S="/volume1/@appstore/PlexMediaServer/Plex SQLite"
cp "$D/com.plexapp.plugins.library.db" ~/orig.db
"$S" ~/orig.db ".recover" > ~/recover.sql
"$S" ~/recovered.db < ~/recover.sql
"$S" ~/recovered.db "DROP TABLE IF EXISTS lost_and_found; PRAGMA integrity_check;"   # expect: ok
```

Compare row counts (`metadata_items`, `media_items`) with the newest backup
(`com.plexapp.plugins.library.db-YYYY-MM-DD`). If the recovered copy is at
least as complete, move the damaged `.db`, `-wal` and `-shm` aside, copy the
recovered file in, `sudo chown PlexMediaServer:PlexMediaServer` it and
`sudo synopkg start PlexMediaServer`. Otherwise restore the newest backup the
same way. `.recover` kept all 30,153 items in December 2026.

## Preventing it

- Find out why pve-rog stops abruptly; a UPS with automatic shutdown, if it
  is power.
- DSM's Snapshot Replication can snapshot the `PlexMediaServer` shared folder
  daily on the Btrfs volume, for restores that lose at most a day.
