# WHY: the retired homeserver LXC guest (nch-sny.16; archived 2026-12-21, nch-sny.76.7):
# container plumbing plus homeserver-services, which quartz now runs. Kept for rollback.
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
