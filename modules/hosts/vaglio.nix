# WHY: Dedicated Vaglio (Roundtable) LXC guest as a Clan candidate (nch-sny.14).
{ den, ... }:
{
  den.aspects.vaglio = {
    includes = with den.aspects; [
      nixos-base
      lxc-core
      lxc-networking
      console-password
      nix-cache-auth
      remote-builder-client
      home-manager-users
      service-roundtable
    ];

    nixos = {
      system.stateVersion = "25.11";
      time.timeZone = "America/Toronto";
    };

    provides.deepwatrcreatur.includes = [ den.aspects.user-server ];
  };
}
