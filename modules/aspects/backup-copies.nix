# Second copies of the Borg repositories this machine holds, so that losing its
# disk does not lose every backup (docs/disaster-recovery.md#second-copies).
{
  den.aspects.backup-copies.nixos =
    { config, lib, pkgs, ... }:
    {
      clan.core.vars.generators.backup-copies = {
        files.password = { };
        runtimeInputs = [ pkgs.openssl ];
        script = ''openssl rand -hex 32 > "$out/password"'';
      };

      services.restic.backups.synology = {
        # WHY: the repositories are already encrypted; restic adds dated
        # versions, so a damaged or emptied repository cannot replace the good
        # copies.
        paths = lib.mapAttrsToList (_: repo: repo.path) config.services.borgbackup.repos;
        repository = "/storage/backups/homelab-restic";
        initialize = true;
        passwordFile = config.clan.core.vars.generators.backup-copies.files.password.path;
        # The clients write at 01:00 and take a minute or two. A copy taken
        # while Borg writes might not open.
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
