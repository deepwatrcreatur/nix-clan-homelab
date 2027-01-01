# Verify the guard is actually wired before the Synology job stages or initializes.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      emerald = config.flake.nixosConfigurations.emerald;
      service = emerald.config.systemd.services.restic-backups-synology;
      guard = emerald.pkgs.callPackage ./_packages/require-synology-mount.nix { };
      source = emerald.config.fileSystems."/storage".device;
    in
    {
      checks.backup-copy-destination =
        assert lib.assertMsg (lib.elem "storage.mount" service.wants && lib.elem "storage.mount" service.after)
          "The Synology backup must attempt the storage mount before running.";
        assert lib.assertMsg (
          lib.hasPrefix "${lib.getExe guard} /storage ${lib.escapeShellArg source}\n" service.preStart
        ) "The Synology mount guard must run before Restic preparation and initialization.";
        pkgs.runCommand "backup-copy-destination-check" {
          nativeBuildInputs = [
            pkgs.bash
            pkgs.util-linux
            (pkgs.callPackage ./_packages/require-synology-mount.nix { })
          ];
        } ''
          bash ${./_tests/backup-copy-destination.sh} ${./_packages/require-synology-mount.sh}
          touch "$out"
        '';
    };
}
