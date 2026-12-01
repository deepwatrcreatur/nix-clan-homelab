# WHY: Podman container LXC guest as a Clan candidate (nch-sny.15), composing
# podman-base and all 8 atomic container service aspects.
{ den, ... }:
{
  den.aspects.podman = {
    includes = with den.aspects; [
      nixos-base
      lxc-core
      lxc-networking
      console-password
      nix-cache-auth
      remote-builder-client
      home-manager-users
      podman-base
      service-plex
      service-paperless
      service-nightscout
      service-librelinkup
      service-scrypted
      service-homeassistant
      service-netalertx
      service-graylog
    ];

    nixos = {
      system.stateVersion = "25.05";
      time.timeZone = "America/Toronto";
      users.users.deepwatrcreatur.extraGroups = [ "podman" ];
    };

    provides.deepwatrcreatur = {
      includes = [ den.aspects.user-server ];
      homeManager =
        { pkgs, ... }:
        {
          home.packages = with pkgs; [
            podman-compose
            dive
          ];
        };
    };
  };
}
