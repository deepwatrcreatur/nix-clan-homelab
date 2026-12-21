# WHY: Central homelab landing page and dashboard (Homepage) wired to Clan's
# homelab inventory for homeserver (nch-sny.16).
{ config, lib, ... }:
let
  domain = config.homelab.domain;
  hosts = config.homelab.hosts;
  # WHY: generated from the inventory, so a device appears here once it has a
  # managementUrl in inventory/hosts.nix (ported from unified; nch-uqn).
  networkingServices = lib.mapAttrsToList (name: host: {
    ${if host.description != "" then host.description else name} = {
      icon = "mdi-switch";
      href = host.managementUrl;
      description = name;
      ping = host.addresses.ip;
    };
  }) (lib.filterAttrs (_: host: host.managementUrl != null && !host.archived) hosts);
in
{
  den.aspects.service-homepage.nixos =
    { config, ... }:
    let
      # WHY: the host serving the dashboard (homeserver, later quartz) must
      # accept requests to its own address.
      selfIp = hosts.${config.networking.hostName}.addresses.ip;
      # WHY: quartz also answers on the retired homeserver LXC's address
      # (nch-sny.76.7), where bookmarks to the dashboard still point.
      legacyIp = hosts.homeserver.addresses.ip;
    in
    {
    # WHY: the status dots exec ping as homepage's DynamicUser. homeserver is
    # an unprivileged LXC with no setuid/cap ping wrapper, so ping needs
    # unprivileged ICMP sockets for that group (nch-f46h). The range must stay within
    # the container's mapped gids: "0 2147483647" is rejected with EINVAL.
    boot.kernel.sysctl."net.ipv4.ping_group_range" = "0 65535";

    services.homepage-dashboard = {
      enable = true;
      listenPort = 8082;
      openFirewall = true;
      allowedHosts = "homelab.${domain},${selfIp}:8082,${legacyIp}:8082,127.0.0.1:8082,localhost:8082";

      settings = {
        title = "Deepwater Homelab";
        header = "Deepwater Creature Homelab";
        theme = "dark";
        color = "slate";
        layout = {
          "Status & Infrastructure" = {
            style = "row";
            columns = 5;
          };
          "Core Applications" = {
            style = "row";
            columns = 4;
          };
          "Hypervisors & Storage" = {
            style = "row";
            columns = 3;
          };
          "Networking" = {
            style = "row";
            columns = 4;
          };
        };
      };

      widgets = [
        {
          resources = {
            cpu = true;
            memory = true;
            disk = "/";
          };
        }
      ];

      services = [
        {
          "Status & Infrastructure" = [
            {
              "Fleet Status" = {
                icon = "gatus.png";
                href = "https://status.${domain}";
                description = "Automated fleet reachability & uptime monitor";
                widget = {
                  type = "gatus";
                  url = "http://127.0.0.1:8085";
                };
              };
            }
            {
              "Router Console" = {
                icon = "router.png";
                href = "https://dashboard.${domain}";
                description = "nix-router-optimized hardware & firewall console";
                ping = "10.10.10.1";
              };
            }
            {
              "Technitium DNS" = {
                icon = "technitium-dns-server.png";
                href = "https://technitium.${domain}";
                description = "Core network DNS server";
                ping = "10.10.10.1";
              };
            }
            {
              "Grafana" = {
                icon = "grafana.png";
                href = "https://grafana.${domain}";
                description = "Telemetry & time-series dashboards";
                ping = "10.10.10.1";
              };
            }
            {
              "Attic Observatory" = {
                icon = "mdi-package-variant-closed";
                href = "http://attic-cache.${domain}:8082";
                description = "Nix binary cache contents & usage";
                ping = hosts.emerald.addresses.ip;
              };
            }
          ];
        }
        {
          "Core Applications" = [
            {
              "Home Assistant" = {
                icon = "home-assistant.png";
                href = "https://home-assistant.${domain}";
                description = "Home automation controller";
                ping = hosts.podman.addresses.ip;
              };
            }
            {
              "Authentik" = {
                icon = "authentik.png";
                href = "https://authentik.${domain}";
                description = "Identity provider & SSO gateway";
                ping = hosts.authentik-host.addresses.ip;
              };
            }
            {
              "Scrypted" = {
                icon = "scrypted.png";
                href = "https://scrypted.${domain}";
                description = "Video streaming & NVR integration";
                ping = hosts.scrypted-lxc.addresses.ip;
              };
            }
            {
              "Paperless-ngx" = {
                icon = "paperless-ngx.png";
                href = "https://paperless.${domain}";
                description = "Document archiving system";
                ping = hosts.podman.addresses.ip;
              };
            }
          ];
        }
        {
          "Hypervisors & Storage" = [
            {
              "Proxmox (ROG)" = {
                icon = "proxmox.png";
                href = "https://${hosts.pve-rog.addresses.ip}:8006";
                description = "Primary compute & container hypervisor";
                ping = hosts.pve-rog.addresses.ip;
              };
            }
            {
              "Proxmox (Strix)" = {
                icon = "proxmox.png";
                href = "https://${hosts.pve-strix.addresses.ip}:8006";
                description = "Secondary virtualization hypervisor";
                ping = hosts.pve-strix.addresses.ip;
              };
            }
            {
              "Synology DSM" = {
                icon = "synology.png";
                href = "https://synology.${domain}";
                description = "Storage & backup management";
                ping = hosts.synology-dsm.addresses.ip;
              };
            }
          ];
        }
        { "Networking" = networkingServices; }
      ];
    };
  };
}
