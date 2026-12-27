# WHY: Dedicated Authentik identity provider LXC guest as a Clan candidate (nch-sny.17).
{ den, ... }:
{
  den.aspects.authentik-host = {
    includes = with den.aspects; [
      nixos-base
      lxc-core
      lxc-networking
      console-password
      nix-cache-auth
      remote-builder-client
      home-manager-users
      podman-base
      service-authentik
    ];

    nixos = {
      system.stateVersion = "25.11";
      time.timeZone = "America/Toronto";
    };

    provides.deepwatrcreatur = {
      includes = [ den.aspects.user-server ];
      homeManager =
        { pkgs, ... }:
        {
          home.packages = with pkgs; [
            jq
            postgresql
            redis
          ];
        };
    };
  };
}
