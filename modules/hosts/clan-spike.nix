# Disposable spike VM on pve-rog (beads nch-sny.1-.6, nch-sny.37.7).
{
  config,
  den,
  lib,
  ...
}:
{
  den.aspects.clan-spike = {
    includes = [
      den.aspects.nixos-base
      den.aspects.host-hardening
      den.aspects.console-password
      den.aspects.nix-cache-auth
      den.aspects.remote-builder-client
      den.aspects.workstation-user-secrets
      den.aspects.workstation-herdr-mobile
    ];

    provides.deepwatrcreatur = {
      includes = [
        den.aspects.user-workstation-shell
        den.aspects.user-workstation-developer
      ];
      # WHY: clan-spike is a headless VM; keep herdr-core (hc + autostart +
      # linger + mobile keys) for nch-sny.37.7 without pulling the GUI app.
      homeManager.programs.herdr = {
        desktopApp.enable = lib.mkForce false;
        core.enable = true;
      };
    };

    nixos =
      { config, pkgs, ... }:
      let
        clanVar = config.clan.core.vars.generators.spike-test.files.token.path;
      in
      {
        imports = [
          ../../machines/clan-spike/disko.nix
        ];
        system.stateVersion = "26.05";

        # nch-sny.3: verify clan var generation and runtime delivery on the spike VM.
        clan.core.vars.generators.spike-test = {
          files.token = { };
          runtimeInputs = [ pkgs.openssl ];
          script = ''openssl rand -hex 16 > "$out"/token'';
        };

        systemd.services.spike-secrets-check = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.Type = "oneshot";
          script = ''
            echo "${clanVar}: $(${pkgs.coreutils}/bin/wc -c < "${clanVar}") bytes"
          '';
        };
      };
  };

  perSystem =
    { pkgs, ... }:
    let
      spike = config.flake.nixosConfigurations.clan-spike.config;
      home = spike.home-manager.users.deepwatrcreatur;
    in
    {
      checks.clan-spike-home-port =
        assert spike.users.users.deepwatrcreatur.linger;
        assert home.programs.herdr.core.enable;
        assert home.programs.herdr.core.autostart;
        assert !home.programs.herdr.desktopApp.enable;
        assert home.programs.fnox.enable;
        assert home.programs.fnox.sshIdentity.enable;
        assert home.programs.fnox.gitCredentialHelper.enable;
        assert home.programs.beads.enable;
        assert home.programs.worktrunk.enable;
        assert home.programs.jj.enable;
        assert lib.hasInfix "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" home.home.file.".ssh/known_hosts_managed".text;
        assert spike.clan.core.vars.generators ? workstation-user-secrets;
        builtins.seq spike.system.build.toplevel.drvPath (
          pkgs.runCommand "clan-spike-home-port" { } "touch $out"
        );
    };
}
