# WHY: NetAlertX network scanner and device tracker container stack aspect (nch-sny.15).
{ ... }:
{
  den.aspects.service-netalertx.nixos = { config, lib, pkgs, ... }: {
    clan.core.state.netalertx = (import ../_nixos/container-backup.nix { inherit config lib pkgs; }).mkFileState {
      name = "netalertx";
      container = "netalertx";
      dirs = [ "/var/lib/netalertx/config" "/var/lib/netalertx/db" ];
    };

    services.containerStacks.netalertx = {
      # WHY: Host networking is required for layer-2 ARP discovery.
      network = "host";

      containers.netalertx = {
        image = "ghcr.io/jokob-sk/netalertx:latest";
        # WHY: current images read /data/{config,db}. The old /app mounts were
        # silently ignored, so the in-container default config arp-scanned all
        # of 10.10.0.0/16 with --retry=6, flooding the LAN with broadcasts and
        # making the standby router miss VRRP adverts (nch-1gm). Logs now live
        # in the image's tmpfs /tmp/log.
        volumes = [
          "/var/lib/netalertx/config:/data/config"
          "/var/lib/netalertx/db:/data/db"
        ];
        environment = {
          PORT = "20211";
          TZ = "America/New_York";
          # WHY: SCAN_SUBNETS is not read from the environment; the image applies
          # APP_CONF_OVERRIDE on every start, so the scan scope stays pinned even
          # if app.conf is edited in the UI. Keep it to one /24.
          APP_CONF_OVERRIDE = builtins.toJSON {
            SCAN_SUBNETS = "['10.10.11.0/24 --interface=eth0']";
          };
        };
        extraOptions = [
          "--cap-add=NET_ADMIN"
          "--cap-add=NET_RAW"
        ];
      };

      # WHY: the entrypoint chowns /data to the image's netalertx user (20211);
      # match it so tmpfiles does not flip ownership back to root at boot.
      directories = map
        (path: {
          inherit path;
          mode = "0755";
          user = "20211";
          group = "20211";
        })
        [
          "/var/lib/netalertx/config"
          "/var/lib/netalertx/db"
        ];

      firewall.allowedTCPPorts = [ 20211 ];
    };
  };
}
