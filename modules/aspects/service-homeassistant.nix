# WHY: Home Assistant Core container stack aspect (nch-sny.15).
{ ... }:
{
  den.aspects.service-homeassistant.nixos = { config, lib, pkgs, ... }: {
    clan.core.state.homeassistant = (import ../_nixos/container-backup.nix { inherit config lib pkgs; }).mkFileState {
      name = "homeassistant";
      container = "homeassistant";
      dirs = [ "/var/lib/homeassistant" ];
    };

    services.containerStacks.homeassistant = {
      # WHY: Host networking is required for mDNS, SSDP, and DHCP discovery.
      network = "host";

      containers.homeassistant = {
        image = "ghcr.io/home-assistant/home-assistant:stable";
        volumes = [
          "/var/lib/homeassistant:/config"
          "/etc/localtime:/etc/localtime:ro"
        ];
        environment = {
          TZ = "America/Toronto";
        };
      };

      directories = [
        {
          path = "/var/lib/homeassistant";
          mode = "0755";
          user = "root";
          group = "root";
        }
      ];

      firewall.allowedTCPPorts = [ 8123 ];
    };
  };
}
