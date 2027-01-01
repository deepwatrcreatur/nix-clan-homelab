# Services only the inventory primary router runs, ported from unified's
# hosts/nixos/router (caddy.nix, configuration.nix, service-capability.nix
# and role.nix) when elitedesk became the permanent primary (nch-sny.22).
# INVARIANT: everything here is gated on routerRole.full; a standby or a
# promoted standby never serves public ingress or PXE.
{ inputs, fleet, gateway }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  enable = config.routerRole.full;
  domain = fleet.domain;
  paperless = fleet.webServices.paperless;
  hosts = fleet.hosts;
  lanCidr = fleet.networks.lan.cidr;
  fqdn = label: "${label}.${domain}";
  tokenFile = config.clan.core.vars.generators.router-cloudflare-api-token.files.value.path;
  snmpPollCommunityFile = config.clan.core.vars.generators.router-snmp-poll-community.files.value.path;
  # WHY: snmp_exporter 0.30.1 did not expand env vars in a second --config.file
  # during live testing; rendering the auth block from a systemd credential at
  # start keeps the community out of /nix/store and preserves 0400 var perms.
  snmpAuthRenderScript = pkgs.writeShellApplication {
    name = "router-snmp-exporter-render-auth";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      umask 077
      # SECURITY: stream the credential via stdin so it never appears in argv.
      tr -d '\r\n' < "$CREDENTIALS_DIRECTORY/community" \
        | jq -Rs '
            if length == 0 then
              ("router-snmp-exporter-render-auth: empty SNMP poll community\n" | halt_error(1))
            else
              { auths: { homelab_v2: { version: 2, community: . } } }
            end
          ' \
        > /run/prometheus-snmp-exporter/auth.yml
    '';
  };
  # WHY: PXE runs on the node's own LAN address, not the VIP, so it does not
  # depend on VRRP state and iVentoy never waits for an address it lacks. A
  # non-VRRP primary holds only the gateway.
  node = config.routerRole.node;
  pxeAddress = if node.mode == "vrrp" then builtins.head (lib.splitString "/" node.lanAddress) else gateway;

  # WHY: LAN, active trusted overlay VPNs (inventory/networks.nix) and loopback.
  trusted = "remote_ip ${lib.concatStringsSep " " fleet.trustedRemoteIps}";
  restricted = upstream: ''
    @trusted ${trusted}
    handle @trusted {
      ${upstream}
    }
    respond "Access restricted to home LAN and Tailnet" 403
  '';
  # Authentik forward auth for LAN/tailnet clients; everyone else gets 403.
  authenticated = upstream: ''
    @trustedOutpost {
      ${trusted}
      path /outpost.goauthentik.io/*
    }
    @trustedApp {
      ${trusted}
      not path /outpost.goauthentik.io/*
    }
    handle @trustedOutpost {
      reverse_proxy ${hosts.authentik-host.addresses.ip}:9000
    }
    handle @trustedApp {
      forward_auth ${hosts.authentik-host.addresses.ip}:9000 {
        uri /outpost.goauthentik.io/auth/caddy
        copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Email X-Authentik-Name X-Authentik-Uid X-Authentik-Jwt
      }
      reverse_proxy ${upstream}
    }
    handle {
      respond "Access restricted to home LAN and Tailnet" 403
    }
  '';
  insecureHttps = target: ''
    reverse_proxy https://${target} {
      transport http {
        tls_insecure_skip_verify
      }
    }
  '';

  # SECURITY: a name reaches the internet through this list, not through public
  # DNS: Caddy answers any Host header on the WAN address. Each name without
  # `restricted` or `authenticated` must be listed, with its reason, in
  # modules/router-ingress-check.nix.
  virtualHosts = {
    "${domain}".extraConfig = "redir https://x.com/deepwatrcreatur permanent";
    "${fqdn "www"}".extraConfig = "redir https://x.com/deepwatrcreatur permanent";
    "${fqdn "dashboard"}".extraConfig = restricted "reverse_proxy 127.0.0.1:8888";
    "${fqdn "status"}".extraConfig = authenticated "${hosts.homeserver.addresses.ip}:8085";
    "${fqdn "homelab"}".extraConfig = authenticated "${hosts.homeserver.addresses.ip}:8082";
    "${fqdn "home-assistant"}".extraConfig = "reverse_proxy ${hosts.homeassistant.addresses.ip}:8123";
    "${fqdn "authentik"}".extraConfig = "reverse_proxy ${hosts.authentik-host.addresses.ip}:9000";
    ${paperless.fqdn}.extraConfig = "reverse_proxy ${paperless.address}:${toString paperless.port}";
    "${fqdn "nightscout"}".extraConfig = "reverse_proxy ${hosts.podman.addresses.ip}:11337";
    "${fqdn "netalertx"}".extraConfig = restricted "reverse_proxy ${hosts.podman.addresses.ip}:20211";
    "${fqdn "graylog"}".extraConfig = restricted "reverse_proxy ${hosts.podman.addresses.ip}:9000";
    "${fqdn "scrypted"}".extraConfig = ''
      reverse_proxy https://${hosts.scrypted-lxc.addresses.ip}:10443 {
        transport http {
          tls_insecure_skip_verify
        }
        header_up Host {host}
        header_up X-Real-IP {remote_host}
        header_up X-Forwarded-For {remote_host}
        header_up X-Forwarded-Proto {scheme}
      }
    '';
    "${fqdn "grafana"}".extraConfig = restricted "reverse_proxy 127.0.0.1:3001";
    # SECURITY: iVentoy's web UI has no login and its API controls PXE; the
    # firewall keeps 26000 to loopback and Authentik guards this name.
    "${fqdn "iventoy"}".extraConfig = authenticated "127.0.0.1:${toString config.services.iventoy.webUiPort}";
    "${fqdn "technitium"}".extraConfig = restricted "reverse_proxy 127.0.0.1:5380";
    "${fqdn "netdata"}".extraConfig = restricted "reverse_proxy 127.0.0.1:19999";
    "${fqdn "prometheus"}".extraConfig = restricted "reverse_proxy 127.0.0.1:9090";
    "${fqdn "evebox"}".extraConfig = restricted "reverse_proxy 127.0.0.1:5636";
    "${fqdn "synology"}".extraConfig = restricted (insecureHttps "${hosts.synology-dsm.addresses.ip}:5001");
    # WHY: Plex on DSM answers the bare path with API XML; send browsers to
    # its web app. Remote clients reach it directly (WAN 32400, below).
    "${fqdn "plex"}".extraConfig = restricted ''
      redir / /web/index.html 302
      reverse_proxy ${hosts.synology-dsm.addresses.ip}:32400
    '';
    # WHY: Keep pve-rog.* pointing at its host IP for direct SSH access;
    # expose its Proxmox web UI over HTTPS via Caddy (LAN/Tailscale-only).
    "${fqdn "proxmox"}".extraConfig = restricted (insecureHttps "${hosts.pve-rog.addresses.ip}:8006");
    # WHY: Allow GitHub App webhook deliveries (HMAC-SHA256 verified by Buildbot) while
    # keeping the Buildbot UI and API strictly LAN/Tailscale-only (Authentik OIDC).
    "${fqdn "ci"}".extraConfig = ''
      @githubWebhook {
        method POST
        path /change_hook/github
      }
      handle @githubWebhook {
        reverse_proxy ${hosts.emerald.addresses.ip}:80
      }
      ${restricted "reverse_proxy ${hosts.emerald.addresses.ip}:80"}
    '';
    # WHY: Redirect buildbot.* to canonical ci.* so Buildbot's buildbotURL and OIDC redirect_uri always match.
    "${fqdn "buildbot"}".extraConfig = restricted "redir https://${fqdn "ci"}{uri} permanent";
  }
  // lib.optionalAttrs fleet.pangolin.enable {
    "${fqdn "pangolin"}".extraConfig = "reverse_proxy 127.0.0.1:3002";
  };

  # WHY: ACME DNS-01 needs Technitium (local resolver) and the Cloudflare API
  # reachable; continue after 45 s so a slow DNS start cannot block ingress.
  waitForDns = pkgs.writeShellScript "router-caddy-wait-for-dns" ''
    for _ in $(seq 1 45); do
      if ${lib.getExe pkgs.curl} --max-time 2 -fsS http://127.0.0.1:5380/api/dns/status >/dev/null 2>&1 \
        && timeout 2s ${pkgs.glibc.bin}/bin/getent ahostsv4 api.cloudflare.com >/dev/null 2>&1; then
        exit 0
      fi
      sleep 1
    done
    echo "router-caddy: DNS was not ready after 45 seconds; continuing" >&2
  '';
  writeCaddyEnv = pkgs.writeShellScript "router-caddy-env" ''
    set -euo pipefail
    install -d -m 0750 -o caddy -g caddy /run/caddy
    token="$(tr -d '\n' < ${tokenFile})"
    test -n "$token"
    umask 077
    printf 'CLOUDFLARE_API_TOKEN=%s\n' "$token" > /run/caddy/caddy.env
    chown caddy:caddy /run/caddy/caddy.env
  '';
in
{
  imports = [
    ./iventoy.nix
    ./rescue-pxe.nix
  ];

  options.routerRole.full = lib.mkOption {
    type = lib.types.bool;
    default = false;
    internal = true;
    description = "Set by router-role on the inventory primary router.";
  };

  config = lib.mkIf enable {
    services.caddy = {
      enable = true;
      email = "deepwatrcreatur@gmail.com";
      package = pkgs.caddy.withPlugins {
        plugins = [ "github.com/caddy-dns/cloudflare@v0.2.3" ];
        hash = "sha256-weP1HzwGvPlLqiAViJus1GN74bps3bI179gomTCb6N4=";
      };
      globalConfig = ''
        email deepwatrcreatur@gmail.com
        acme_dns cloudflare {$CLOUDFLARE_API_TOKEN}
      '';
      virtualHosts =
        lib.mapAttrs (_: vhost: {
          extraConfig = ''
            tls {
              dns cloudflare {$CLOUDFLARE_API_TOKEN}
              resolvers 1.1.1.1 8.8.8.8
            }
            ${vhost.extraConfig}
          '';
        }) virtualHosts
        // lib.optionalAttrs (!config.services.rescue-pxe.enable) {
          # PXE images over plain HTTP on the gateway address.
          "http://${gateway}".extraConfig = ''
            root * /srv/pxe
            file_server browse
          '';
        };
    };
    systemd.services.caddy = {
      after = [ "network-online.target" "technitium-dns-server.service" ];
      wants = [ "network-online.target" "technitium-dns-server.service" ];
      serviceConfig = {
        # GOTCHA: systemd reads EnvironmentFile when it starts each command,
        # so the file ExecStartPre writes is there for ExecStart.
        EnvironmentFile = lib.mkForce [ "-/run/caddy/caddy.env" ];
        ExecStartPre = lib.mkBefore [
          "+${writeCaddyEnv}"
          "${waitForDns}"
        ];
      };
    };

    # PXE: iVentoy in ExternalNet mode behind Kea's per-architecture client
    # classes. Its server IP and DHCP mode are set through its API at every
    # start (docs/pxe-audit.md). External mode would need Kea's UDP 67.
    # services.rescue-pxe replaces it; enabling that is the operator's step
    # (docs/rescue.md#network-boot).
    services.rescue-pxe.address = gateway;
    services.iventoy = {
      enable = !config.services.rescue-pxe.enable;
      isoDir = "/srv/pxe/images";
      openFirewall = false;
      serverAddress = pxeAddress;
      dhcpMode = "externalNet";
      # WHY: iVentoy refuses to start PXE with no image; netboot.xyz is a
      # small menu that installs most distributions over the network.
      images."netboot.xyz.iso" = pkgs.fetchurl {
        url = "https://github.com/netbootxyz/netboot.xyz/releases/download/3.0.3/netboot.xyz.iso";
        hash = "sha256-IgawXBx6jsenpDVt1fgR4ZyAgdfV4ryFbx8/QFnF/tE=";
      };
    };
    services.router-kea.dhcp4.pxe = {
      enable = config.services.iventoy.enable;
      bootServerAddress = pxeAddress;
      # GOTCHA: clients that prefer option 66 over next-server would resolve
      # a name to the VIP; send the same address.
      bootServerName = pxeAddress;
      # GOTCHA: Kea prefers a subnet's boot file to a class's; the client
      # classes below name iVentoy's loader per architecture.
      bootFilename = null;
    };
    services.kea.dhcp4.settings.client-classes = lib.mkIf config.services.iventoy.enable config.services.iventoy.keaClientClasses;
    systemd.services.setup-router-pxe-storage = {
      description = "Prepare router PXE storage directories";
      after = [ "srv-pxe.mount" ];
      wants = [ "srv-pxe.mount" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        install -d -m 0755 /srv/pxe /srv/pxe/images /srv/pxe/ipxe
      '';
    };

    # Static host records synthesized from homelab.hosts (modules/dns-zones.nix)
    # next to Kea's DDNS names.
    services.router.dnsZones = fleet.dns.zones;

    services.router-dns-service = {
      dnssec.enableValidation = true;
      ntpServers = [ gateway ];
      technitium = {
        blockListPresets = [
          "hagezi-normal"
          "hagezi-nrd-14d"
        ];
        blockListUpdateIntervalHours = 24;
      };
    };
    services.router-ntp.lanSubnets = [ lanCidr ];

    # Plex remote access: WAN TCP 32400 to the Synology DSM VM. Logging is
    # rate limited in its own rule so the limit never applies to traffic.
    services.router-firewall.extraWanInRules = ''
      ip daddr ${hosts.synology-dsm.addresses.ip} tcp dport 32400 limit rate 30/minute log prefix "PLEX-FWD: "
      ip daddr ${hosts.synology-dsm.addresses.ip} tcp dport 32400 counter accept comment "Plex Media Server forward from WAN"
    '';
    networking.nftables.tables.plex-remote-access = {
      family = "ip";
      content = ''
        chain prerouting {
          type nat hook prerouting priority dstnat; policy accept;
          iifname "${config.services.router-networking.wan.device}" tcp dport 32400 limit rate 30/minute log prefix "PLEX-DNAT: "
          iifname "${config.services.router-networking.wan.device}" tcp dport 32400 counter dnat to ${hosts.synology-dsm.addresses.ip}:32400 comment "Plex Media Server DNAT"
        }
      '';
    };

    services.iperf3 = {
      enable = true;
      bind = gateway;
    };

    router.monitoring.blackbox = {
      enable = true;
      targets = [
        { name = "AP25 Ruqayya"; target = "10.10.18.20"; }
        { name = "AP22 Nosheen Living"; target = "10.10.18.21"; }
        { name = "AP11 Nosheen Bedroom"; target = "10.10.18.22"; }
        { name = "Core Switch"; target = hosts.sw-main.addresses.ip; }
        { name = "WAN Cloudflare DNS"; target = "1.1.1.1"; }
        { name = "WAN Google DNS"; target = "8.8.8.8"; }
      ];
    };

    # WHY: switches and Synology DSM share a read-only v2c community stored in
    # the router-snmp-poll-community clan var; snmp_exporter merges the runtime
    # auth block onto upstream's snmp.yml modules.
    services.prometheus.exporters.snmp = {
      enable = true;
      listenAddress = "127.0.0.1";
      configurationPath = "${pkgs.prometheus-snmp-exporter.src}/snmp.yml";
      extraFlags = [ "--config.file=/run/prometheus-snmp-exporter/auth.yml" ];
      # GOTCHA: the check copies the file with builtins.path, which rejects a
      # store path; this is upstream's own generated config.
      enableConfigCheck = false;
    };
    systemd.services.prometheus-snmp-exporter.serviceConfig = {
      RuntimeDirectory = "prometheus-snmp-exporter";
      RuntimeDirectoryMode = "0700";
      LoadCredential = [ "community:${snmpPollCommunityFile}" ];
      ExecStartPre = lib.getExe snmpAuthRenderScript;
    };
    # WHY: the DSM VM sees its disks as virtual (QEMU) ones, so only volume
    # space and pool state are real; disk health comes from pve-rog's smartctl
    # exporter (fleet-alerting.nix). Status codes per Synology's MIB guide.
    services.prometheus.ruleFiles = [
      (pkgs.writeText "synology.rules.json" (
        builtins.toJSON {
          groups = [
            {
              name = "synology";
              rules = [
                {
                  alert = "SynologyUnreachable";
                  expr = ''up{job="snmp-synology"} == 0'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "DSM has not answered SNMP for 15 minutes";
                }
                {
                  alert = "SynologyVolumeAlmostFull";
                  expr = ''1 - raidFreeSize{job="snmp-synology",raidName=~"Volume.*"} / raidTotalSize{job="snmp-synology",raidName=~"Volume.*"} > 0.9'';
                  for = "30m";
                  labels.severity = "warning";
                  annotations.summary = "{{ $labels.raidName }} is {{ $value | humanizePercentage }} full";
                }
                {
                  # 11 = Degrade, 12 = Crashed.
                  alert = "SynologyStorageDegraded";
                  expr = ''raidStatus{job="snmp-synology"} == 11 or raidStatus{job="snmp-synology"} == 12'';
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "{{ $labels.raidName }} is degraded or crashed";
                }
                # WHY: Plex on DSM crashed on a corrupt database on Dec 8 and
                # stayed down unnoticed for four days (nch-sny.94).
                {
                  alert = "PlexDown";
                  expr = ''probe_success{job="blackbox-plex"} == 0'';
                  for = "10m";
                  labels.severity = "warning";
                  annotations.summary = "Plex Media Server on DSM has not answered on port 32400 for 10 minutes";
                }
                {
                  alert = "SynologySystemFailed";
                  expr = ''systemStatus{job="snmp-synology"} != 1'';
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "DSM reports its system status as failed";
                }
              ];
            }
          ];
        }
      ))
    ];
    # GOTCHA: nix-router-optimized's blackbox config has only an ICMP module;
    # replace it with the same module plus an HTTP one for Plex.
    services.prometheus.exporters.blackbox.configFile = lib.mkForce (
      pkgs.writeText "blackbox.json" (
        builtins.toJSON {
          modules = {
            icmp = {
              prober = "icmp";
              timeout = "3s";
              icmp.preferred_ip_protocol = "ip4";
            };
            http_2xx = {
              prober = "http";
              timeout = "5s";
              http.preferred_ip_protocol = "ip4";
            };
          };
        }
      )
    );
    services.prometheus.scrapeConfigs = [
      {
        job_name = "blackbox-plex";
        metrics_path = "/probe";
        params.module = [ "http_2xx" ];
        static_configs = [
          {
            # WHY: /identity answers without a Plex token once the server is up.
            targets = [ "http://${hosts.synology-dsm.addresses.ip}:32400/identity" ];
            labels.host = "synology-dsm";
          }
        ];
        relabel_configs = [
          {
            source_labels = [ "__address__" ];
            target_label = "__param_target";
          }
          {
            source_labels = [ "__param_target" ];
            target_label = "instance";
          }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString config.router.monitoring.blackbox.port}";
          }
        ];
      }
      {
        job_name = "aruba-instant-on";
        # quartz runs the exporter and answers on homeserver's address.
        static_configs = [ { targets = [ "${hosts.homeserver.addresses.ip}:9590" ]; } ];
      }
      {
        job_name = "snmp-synology";
        metrics_path = "/snmp";
        params = {
          module = [ "if_mib,synology" ];
          auth = [ "homelab_v2" ];
        };
        static_configs = [
          {
            targets = [ hosts.synology-dsm.addresses.ip ];
            labels.host = "synology-dsm";
          }
        ];
        relabel_configs = [
          { source_labels = [ "__address__" ]; target_label = "__param_target"; }
          { source_labels = [ "__param_target" ]; target_label = "instance"; }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString config.services.prometheus.exporters.snmp.port}";
          }
        ];
      }
      {
        job_name = "snmp-switches";
        metrics_path = "/snmp";
        # WHY: the SG300-52P's if_mib walk takes 10-11 s, over the 10 s
        # default; stay under the 1 m interval (nch-b4k).
        scrape_timeout = "45s";
        params = {
          module = [ "if_mib" ];
          auth = [ "homelab_v2" ];
        };
        static_configs = [
          {
            targets = [ hosts.sw-main.addresses.ip ];
            labels.switch = "sw-main";
          }
          # WHY: the 8x SFP+ switch behind sw-main TE5; its port counters
          # located the 2026-12-07 LAN loop (nch-ku2).
          {
            targets = [ hosts.sw-yuanley-ys100-0008ms.addresses.ip ];
            labels.switch = "sw-yuanley-ys100-0008ms";
          }
          {
            targets = [ hosts.sw-hp-2910al-48g-poe.addresses.ip ];
            labels.switch = "sw-hp-2910al-48g-poe";
          }
          {
            targets = [ hosts.sw-cisco-sg300-52p.addresses.ip ];
            labels.switch = "sw-cisco-sg300-52p";
          }
          {
            targets = [ hosts.sw-linksys-srw224p.addresses.ip ];
            labels.switch = "sw-linksys-srw224p";
          }
        ];
        relabel_configs = [
          { source_labels = [ "__address__" ]; target_label = "__param_target"; }
          { source_labels = [ "__param_target" ]; target_label = "instance"; }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString config.services.prometheus.exporters.snmp.port}";
          }
        ];
      }
    ];
  };
}
