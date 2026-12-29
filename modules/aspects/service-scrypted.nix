# WHY: Scrypted NVR / HomeKit bridge container stack aspect (nch-sny.15).
{ ... }:
{
  den.aspects.service-scrypted.nixos = { config, lib, pkgs, ... }: {
    clan.core.state.scrypted = (import ../_nixos/container-backup.nix { inherit config lib pkgs; }).mkFileState {
      name = "scrypted";
      container = "scrypted";
      dirs = [ "/var/lib/scrypted" ];
    };

    services.containerStacks.scrypted = {
      # WHY: Host networking is required by Scrypted for HomeKit/mDNS.
      network = "host";

      containers.scrypted = {
        image = "koush/scrypted:latest";
        volumes = [
          "/var/lib/scrypted:/server/volume"
        ];
        environment = {
          SCRYPTED_SECURE_PORT = "10443";
        };
      };

      directories = [
        {
          path = "/var/lib/scrypted";
          mode = "0770";
          user = "root";
          group = "root";
        }
      ];

      firewall.allowedTCPPorts = [ 10443 ];
    };
  };
}
