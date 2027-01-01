# WHY: the writable directory under the Synology automount must never become
# an apparently successful second backup on Emerald itself.
{ den, ... }:
{
  den.aspects.backup-copies.includes = [ den.aspects.backup-copy-destination-guard ];

  den.aspects.backup-copy-destination-guard.nixos =
    { config, lib, pkgs, ... }:
    let
      guard = pkgs.callPackage ../_packages/require-synology-mount.nix { };
      source = config.fileSystems."/storage".device;
    in
    {
      systemd.services.restic-backups-synology = {
        # WHY: attempt the mount even when its automount is inactive. A soft
        # dependency lets the explicit preStart check fail the backup unit
        # (rather than silently skipping it) if storage.mount fails.
        wants = [ "storage.mount" ];
        after = [ "storage.mount" ];

        # WHY: nixpkgs restic invokes backupPrepareCommand and initializes the
        # repository in preStart. Run this guard before either.
        preStart = lib.mkBefore ''
          ${lib.getExe guard} /storage ${lib.escapeShellArg source}
        '';
      };
    };
}
