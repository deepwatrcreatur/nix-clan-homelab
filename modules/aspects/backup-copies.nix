# Second copies of the Borg repositories this machine holds, so that losing its
# disk does not lose every backup (docs/disaster-recovery.md#second-copies).
{
  den.aspects.backup-copies.nixos =
    { config, lib, pkgs, ... }:
    let
      staging = "/var/lib/borgbackup-copy";
      repos = lib.mapAttrs (_: repo: repo.path) config.services.borgbackup.repos;
      stageRepos = pkgs.callPackage ../_packages/stage-borg-repos.nix { };
    in
    {
      # Reflinks, so this takes almost no space on btrfs.
      systemd.tmpfiles.rules = [ "d ${staging} 0700 borg borg -" ];

      clan.core.vars.generators.backup-copies = {
        files.password = { };
        runtimeInputs = [ pkgs.openssl ];
        script = ''openssl rand -hex 32 > "$out/password"'';
      };

      services.restic.backups.synology = {
        # WHY: the repositories are already encrypted; restic adds dated
        # versions, so a damaged or emptied repository cannot replace the good
        # copies.
        paths = map (name: "${staging}/${name}") (lib.attrNames repos);
        # WHY: a repository copied while Borg writes to it might not open.
        backupPrepareCommand = ''
          ${pkgs.util-linux}/bin/runuser -u borg -- ${lib.getExe stageRepos} ${staging} ${lib.escapeShellArgs (lib.attrValues repos)}
        '';
        repository = "/storage/backups/homelab-restic";
        initialize = true;
        passwordFile = config.clan.core.vars.generators.backup-copies.files.password.path;
        # After the clients' 01:00 jobs, which take a minute or two.
        timerConfig = {
          OnCalendar = "03:30";
          Persistent = true;
        };
        pruneOpts = [
          "--keep-daily 14"
          "--keep-weekly 8"
          "--keep-monthly 6"
        ];
        runCheck = true;
        checkOpts = [ "--read-data-subset=5%" ];
      };
    };
}
