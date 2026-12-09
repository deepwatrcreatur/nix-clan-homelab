# Validation for clan-core borgbackup wiring and an end-to-end encrypted
# backup + restore drill onto a scratch path (nch-a9a.1).
{
  config,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
    let
      elitedesk = config.flake.nixosConfigurations.elitedesk.config;
      router = config.flake.nixosConfigurations.router.config;
      emerald = config.flake.nixosConfigurations.emerald.config;
      hasBackupWiring =
        cfg:
        cfg.clan.core.state ? technitium
        && cfg.clan.core.state ? kea
        && cfg.clan.core.state ? router-grafana
        && cfg.clan.core.backups.providers ? borgbackup
        && cfg.services.borgbackup.jobs ? emerald
        && lib.elem "/var/lib/technitium-dns-server" cfg.services.borgbackup.jobs.emerald.paths
        && lib.elem "/var/lib/kea" cfg.services.borgbackup.jobs.emerald.paths
        && lib.elem "/var/log/router/grafana" cfg.services.borgbackup.jobs.emerald.paths
        # nch-yeb: snapshot grafana.db, skip the live file.
        && cfg.clan.core.state.router-grafana.preBackupScript != null
        && lib.hasInfix ".backup" cfg.clan.core.state.router-grafana.preBackupScript
        && lib.elem "${cfg.services.grafana.dataDir}/data/grafana.db" cfg.services.borgbackup.jobs.emerald.exclude;
    in
    {
      checks.borgbackup-restore =
        assert lib.assertMsg (lib.elem "backup" config.homelab.hosts.elitedesk.roles) "elitedesk: missing explicit backup role";
        assert lib.assertMsg (lib.elem "backup" config.homelab.hosts.router.roles) "router: missing explicit backup role";
        assert lib.assertMsg (hasBackupWiring elitedesk) "elitedesk: borgbackup job or clan.core.state wiring missing";
        assert lib.assertMsg (hasBackupWiring router) "router: borgbackup job or clan.core.state wiring missing";
        assert elitedesk.services.borgbackup.jobs.emerald.repo == "borg@emerald.${config.homelab.domain}:.";
        assert router.services.borgbackup.jobs.emerald.repo == "borg@emerald.${config.homelab.domain}:.";
        assert emerald.services.borgbackup.repos.elitedesk.path == "/var/lib/borgbackup/elitedesk";
        assert emerald.services.borgbackup.repos.router.path == "/var/lib/borgbackup/router";
        pkgs.runCommand "borgbackup-restore-drill" {
          nativeBuildInputs = [
            pkgs.borgbackup
            pkgs.jq
          ];
        } ''
          export HOME="$TMPDIR/home"
          printf '%s' "drill" > "$TMPDIR/repo-key"
          export BORG_PASSCOMMAND="cat $TMPDIR/repo-key"
          export BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes
          mkdir -p "$HOME" "$TMPDIR/repo" "$TMPDIR/src/var/lib/technitium-dns-server" \
            "$TMPDIR/src/var/lib/kea" "$TMPDIR/src/var/log/router/grafana" "$TMPDIR/restore"

          # 1. Seed sample router state files.
          echo "zone-serial=2026112901" > "$TMPDIR/src/var/lib/technitium-dns-server/deepwatercreature.com.zone"
          echo "10.10.10.60,ec:71:db:04:df:fd,420doorbell" > "$TMPDIR/src/var/lib/kea/dhcp4.leases"
          echo '{"title":"Router Hardware"}' > "$TMPDIR/src/var/log/router/grafana/dashboard.json"

          # 2. Initialize repokey-encrypted Borg repo and create a zstd archive.
          borg init --encryption=repokey "$TMPDIR/repo"
          (
            cd "$TMPDIR/src"
            borg create --compression auto,zstd "$TMPDIR/repo::drill-01" \
              var/lib/technitium-dns-server \
              var/lib/kea \
              var/log/router/grafana
          )

          # 3. Verify archive listing matches clan-core's borgbackup-list format.
          archive="$(borg list --json "$TMPDIR/repo" | jq -r '.archives[0].archive')"
          test "$archive" = "drill-01"

          # 4. Delete source state and restore into scratch path.
          rm -rf "$TMPDIR/src"
          (
            cd "$TMPDIR/restore"
            borg extract "$TMPDIR/repo::$archive"
          )

          # 5. Assert every restored file matches byte-for-byte.
          grep -qx "zone-serial=2026112901" "$TMPDIR/restore/var/lib/technitium-dns-server/deepwatercreature.com.zone"
          grep -qx "10.10.10.60,ec:71:db:04:df:fd,420doorbell" "$TMPDIR/restore/var/lib/kea/dhcp4.leases"
          grep -qx '{"title":"Router Hardware"}' "$TMPDIR/restore/var/log/router/grafana/dashboard.json"

          touch "$out"
        '';
    };
}
