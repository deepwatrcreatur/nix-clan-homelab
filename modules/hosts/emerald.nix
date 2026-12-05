# WHY: Emerald host composition as a Clan machine (MSI Tomahawk, desktop, Attic cache server,
# Tesla P40 GPU inference host, and developer workstation) (docs/emerald-migration.md#part-2).
{ den, inputs, ... }:
{
  den.aspects.emerald = {
    includes = with den.aspects; [
      nixos-base
      console-password
      nix-cache-auth
      home-manager-users
      linuxbrew
      desktop-media-players
      desktop-network-shares
      desktop-plasma
      hardware-amdgpu-power-saving
      synology-shares
      rclone-client
      workstation-herdr-mobile
      workstation-keyboards
      workstation-user-secrets
      orca-ide
      oxidezap
      t3code
      iperf3
      attic-server
      attic-observatory
      inference-ollama
      inference-strata
      btrfs-snapper
      hardware-printer-phoenix-m477
      ci-buildbot-nix
    ];

    nixos =
      { lib, pkgs, ... }:
      {
        system.stateVersion = "25.05";

        hardware.logitech.wireless = {
          enable = true;
          enableGraphical = true;
        };

        imports = [
          inputs.clan-core.inputs.disko.nixosModules.disko
          inputs.strata.nixosModules.default
          inputs.nix-omarchy-screen-mirroring.nixosModules.default
          inputs.nix-omarchy-iphone-mirror.nixosModules.default
          ../../machines/emerald/disko.nix
          ../../machines/emerald/hardware-configuration.nix
          ../../machines/emerald/networking.nix
        ];

        services.omarchy-screen-mirroring.enable = true;
        services.omarchy-iphone-mirror.enable = true;
        services.tailscale.enable = true;

        environment.systemPackages = with pkgs; [
          google-chrome
          firefox
          vivaldi
          flameshot
          (callPackage ../_packages/omasnap.nix { })
        ];

        programs.strata = {
          enable = true;
          defaultFileManager = true;
        };

        programs.nix-ld.enable = true;
        programs.linuxbrew = {
          enableSystemSetup = true;
          owner = "deepwatrcreatur";
        };

        users.users.deepwatrcreatur.linger = true;

        time.timeZone = "America/Toronto";
        i18n.defaultLocale = "en_CA.UTF-8";

        boot.loader.systemd-boot.enable = lib.mkDefault true;
        boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
      };

    provides.deepwatrcreatur.includes = with den.aspects; [
      user-workstation-shell
      user-workstation-developer
      user-workstation-desktop
      user-workstation-plasma
    ];

    provides.deepwatrcreatur.homeManager.home.stateVersion = "25.11";
  };
}
