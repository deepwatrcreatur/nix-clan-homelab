# WHY: Homeserver LXC guest as a Clan candidate (nch-sny.16), composing
# Homebridge, Semaphore, Roundtable, RustDesk, Gatus, Aruba Instant On exporter,
# Homepage dashboard, iperf3, and declarative-runtime.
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
      iperf3
      service-homebridge
      service-semaphore
      service-roundtable
      service-rustdesk-server
      service-gatus
      service-aruba-instant-on
      service-homepage
      declarative-runtime
    ];

    nixos = {
      system.stateVersion = "25.05";
      time.timeZone = "America/Toronto";
    };

    provides.deepwatrcreatur.includes = [ den.aspects.user-server ];
  };
}
