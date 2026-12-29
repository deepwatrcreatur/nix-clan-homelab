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
      emerald = config.flake.nixosConfigurations.emerald.config;
      podman = config.flake.nixosConfigurations.podman.config;
      authentik = config.flake.nixosConfigurations.authentik-host.config;
      pathsOf = cfg: cfg.services.borgbackup.jobs.emerald.paths;
      # Containers without state worth keeping, and where the others' state is.
      stateless = [ "librelinkup-bridge" "opensearch" "paperless-redis" ];
      stateOf = {
        paperless-ngx = "paperless";
        paperless-db = "paperless";
        nightscout-mongo = "nightscout";
        mongodb = "graylog";
      };
      uncovered = lib.filter (
        name:
        !(lib.elem name stateless) && !(lib.elem "/var/backup/containers/${stateOf.${name} or name}" (pathsOf podman))
      ) (lib.attrNames podman.virtualisation.oci-containers.containers);
      stateScripts = lib.concatMap (
        cfg:
        lib.concatLists (
          lib.mapAttrsToList (
            name: state:
            lib.mapAttrsToList (kind: text: pkgs.writeText "${kind}-${name}" "#!/bin/bash\nset -eu -o pipefail\n${text}\n") (
              lib.filterAttrs (_: text: text != null) { inherit (state) preBackupScript postRestoreScript; }
            )
          ) (lib.filterAttrs (name: _: name != "authentik") cfg.clan.core.state)
        )
      ) [ podman authentik ];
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
        assert lib.assertMsg (hasBackupWiring elitedesk) "elitedesk: borgbackup job or clan.core.state wiring missing";
        assert elitedesk.services.borgbackup.jobs.emerald.repo == "borg@emerald.${config.homelab.domain}:.";
        assert emerald.services.borgbackup.repos.elitedesk.path == "/var/lib/borgbackup/elitedesk";
        assert lib.assertMsg (lib.all (
          job:
          lib.sort lib.lessThan (map baseNameOf emerald.services.restic.backups.${job}.paths)
          == lib.attrNames emerald.services.borgbackup.repos
        ) [ "synology" "mega" ]) "emerald: both copies must hold every Borg repository.";
        assert emerald.services.borgbackup.repos ? podman && emerald.services.borgbackup.repos ? authentik-host;
        assert lib.assertMsg (uncovered == [ ]) "podman containers without a backup: ${toString uncovered}; add clan.core.state or list them as stateless.";
        assert lib.elem "/var/backup/postgres/authentik" (pathsOf authentik);
        assert lib.elem "/var/lib/authentik/secrets" (pathsOf authentik);
        pkgs.runCommand "borgbackup-restore-drill" {
          nativeBuildInputs = [
            pkgs.borgbackup
            pkgs.jq
            pkgs.shellcheck
            (pkgs.callPackage ./_packages/stage-borg-repos.nix { })
          ];
        } ''
          shellcheck -S warning ${lib.escapeShellArgs stateScripts}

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

          # The second copy opens without a leftover lock, and replaces an old one.
          mkdir "$TMPDIR/copies"
          stage-borg-repos "$TMPDIR/copies" "$TMPDIR/repo"
          stage-borg-repos "$TMPDIR/copies" "$TMPDIR/repo"
          test ! -e "$TMPDIR/copies/repo/lock.exclusive"
          BORG_BASE_DIR="$TMPDIR/other" borg check --verify-data "$TMPDIR/copies/repo"
          BORG_BASE_DIR="$TMPDIR/other" borg list "$TMPDIR/copies/repo" | grep -q drill-01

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
