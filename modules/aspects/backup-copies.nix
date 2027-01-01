# Second copies of the Borg repositories this machine holds, so that losing its
# disk does not lose every backup (docs/disaster-recovery.md#second-copies).
{
  den.aspects.backup-copies.nixos =
    { config, lib, pkgs, ... }:
    let
      repos = lib.mapAttrs (_: repo: repo.path) config.services.borgbackup.repos;
      stageRepos = pkgs.callPackage ../_packages/stage-borg-repos.nix { };
      vars = config.clan.core.vars.generators;

      # WHY: the repositories are already encrypted; restic adds dated versions,
      # so a damaged or emptied repository cannot replace the good copies.
      # MEGA S4 has no object versions of its own.
      copyVia = staging: settings: {
        paths = map (name: "${staging}/${name}") (lib.attrNames repos);
        # WHY: a repository copied while Borg writes to it might not open.
        backupPrepareCommand = ''
          ${pkgs.util-linux}/bin/runuser -u borg -- ${lib.getExe stageRepos} ${staging} ${lib.escapeShellArgs (lib.attrValues repos)}
        '';
        initialize = true;
        passwordFile = vars.backup-copies.files.password.path;
        pruneOpts = [
          "--keep-daily 14"
          "--keep-weekly 8"
          "--keep-monthly 6"
        ];
        runCheck = true;
        checkOpts = [ "--read-data-subset=5%" ];
      } // settings;
      # After the clients' 01:00 jobs, which take a minute or two.
      at = time: {
        OnCalendar = time;
        Persistent = true;
      };
    in
    {
      # Reflinks, so these take almost no space on btrfs.
      systemd.tmpfiles.rules = [
        "d /var/lib/borgbackup-copy 0700 borg borg -"
        "d /var/lib/borgbackup-copy-mega 0700 borg borg -"
      ];

      clan.core.vars.generators.backup-copies = {
        files.password = { };
        runtimeInputs = [ pkgs.openssl ];
        script = ''openssl rand -hex 32 > "$out/password"'';
      };
      clan.core.vars.generators.backup-mega = {
        prompts.region.description = "MEGA S4 region of the bucket, for example ca-montreal-1";
        prompts.bucket.description = "MEGA S4 bucket name";
        prompts.access-key-id.description = "MEGA S4 access key ID";
        prompts.secret-access-key = {
          description = "MEGA S4 secret access key";
          type = "hidden";
        };
        files.repository = { };
        files.env = { };
        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          read_prompt() { tr -d '[:space:]' < "$prompts/$1"; }
          region="$(read_prompt region)"
          printf 's3:https://s3.%s.megas4.com/%s/homelab-restic' "$region" "$(read_prompt bucket)" > "$out/repository"
          printf 'AWS_DEFAULT_REGION=%s\nAWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' \
            "$region" "$(read_prompt access-key-id)" "$(read_prompt secret-access-key)" > "$out/env"
        '';
      };

      services.restic.backups = {
        synology = copyVia "/var/lib/borgbackup-copy" {
          repository = "/storage/backups/homelab-restic";
          timerConfig = at "03:30";
        };
        mega = copyVia "/var/lib/borgbackup-copy-mega" {
          repositoryFile = vars.backup-mega.files.repository.path;
          environmentFile = vars.backup-mega.files.env.path;
          timerConfig = at "04:30";
        };
      };
    };
}
