# WHY: Homeserver LXC guest as a Clan candidate (nch-sny.16): container
# plumbing plus the homeserver-services aspect, which quartz shares (nch-sny.76).
{ den, ... }:
{
  den.aspects.homeserver = {
    includes = with den.aspects; [
      nixos-base
      lxc-core
      lxc-networking
      console-password
      nix-cache-auth
      remote-builder-client
      home-manager-users
      homeserver-services
    ];

    nixos = {
      system.stateVersion = "25.05";
      time.timeZone = "America/Toronto";
    };

    provides.deepwatrcreatur.includes = [ den.aspects.user-server ];
  };
}
