# Synthesize Technitium DNS zones and RFC 4255/6594 SSHFP records from
# homelab.hosts and committed host public keys.
# WHY: eliminates the router's dependency on Unified's dns-zone.nix and keeps
# DNS A/CNAME/SSHFP records derived from a single inventory source (nch-sny.52).
{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkOption types;
  fleet = config.homelab;
  domain = fleet.domain;
  gateway = fleet.gateway;
  lanCidr = fleet.networks.lan.cidr;

  activeHosts = lib.filterAttrs (_: host: !(host.archived or false)) fleet.hosts;

  # Resolve each active host's SSH Ed25519 public key:
  # 1. Clan-managed host key (vars/per-machine/<host>/openssh/ssh.id_ed25519.pub/value)
  # 2. Top-level host key (keys/<host>-host-ed25519.pub)
  # 3. Legacy host key (keys/legacy-hosts/<host>-host-ed25519.pub)
  hostPublicKeyFile =
    name:
    let
      candidates = [
        (../vars/per-machine + "/${name}/openssh/ssh.id_ed25519.pub/value")
        (../keys + "/${name}-host-ed25519.pub")
        (../keys/legacy-hosts + "/${name}-host-ed25519.pub")
      ];
    in
    lib.findFirst builtins.pathExists null candidates;

  hostPublicKeys = lib.filterAttrs (_: path: path != null) (
    lib.mapAttrs (name: _: hostPublicKeyFile name) activeHosts
  );

  gatewayName = fleet.dns.gateway.name;

  staticHosts =
    # INVARIANT: no active host may take the gateway's name; its record
    # would silently replace the gateway's and every service alias with it.
    assert lib.assertMsg (!(activeHosts ? ${gatewayName}))
      "homelab.dns.gateway.name ${gatewayName} is also an active inventory host.";
    {
      "@" = {
        ipAddress = gateway;
        aliases = [ ];
        ssh = false;
      };
      # WHY: these names follow the gateway (the VRRP MASTER), not a host,
      # so they outlived the host called router (nch-m0m.1). No SSHFP: the
      # key behind the gateway changes with the MASTER.
      ${gatewayName} = {
        ipAddress = gateway;
        aliases = fleet.dns.gateway.aliases
          ++ fleet.dns.serviceAliases
          ++ lib.optional fleet.pangolin.enable "pangolin";
        ssh = false;
      };
    }
    // lib.mapAttrs (
      name: host: {
        ipAddress = host.addresses.ip;
        aliases = host.aliases or [ ];
        ssh = host.includeSsh or false;
      }
    ) (lib.filterAttrs (_: host: (host.addresses.ip or null) != null) activeHosts);
in
{
  options.homelab.dns = {
    gateway = {
      name = mkOption {
        type = types.str;
        default = "router";
        description = "A record for the gateway address (homelab.gateway).";
      };
      aliases = mkOption {
        type = types.listOf types.str;
        default = [
          "dns"
          "dhcp"
          "firewall"
        ];
        description = "CNAME labels for the gateway's own services (DNS, DHCP, firewall).";
      };
    };

    serviceAliases = mkOption {
      type = types.listOf types.str;
      default = [
        "www"
        "buildbot"
        "ci"
        "dashboard"
        "grafana"
        "homelab"
        "home-assistant"
        "authentik"
        "paperless"
        "scrypted"
        "nightscout"
        "roundtable"
        "netalertx"
        "graylog"
        "status"
        "evebox"
        "netdata"
        "prometheus"
        "proxmox"
        "pve-strix-ui"
        "standby-grafana"
        "plex"
        "synology"
        "technitium"
      ];
      description = "Reverse-proxy service CNAME labels pointing at the gateway name (Caddy on the MASTER).";
    };

    externalAliases = mkOption {
      type = types.attrsOf types.str;
      default = {
        "nix-router" = "deepwatrcreatur.github.io";
      };
      description = "Additional CNAME aliases pointing at external or custom targets.";
    };

    zones = mkOption {
      type = types.attrsOf types.attrs;
      readOnly = true;
      description = "Synthesized Technitium DNS zone definitions compatible with services.router.dnsZones.";
    };
  };

  config = {
    homelab.dns.zones = {
      "${domain}" = {
        nameserverIP = gateway;
        allowDynamicUpdates = true;
        aliases = fleet.dns.externalAliases;
        inherit staticHosts;
        reverseZone = {
          enable = true;
          networks = [ lanCidr ];
        };
      };
    };

    perSystem =
      { pkgs, ... }:
      let
        # Deterministic RFC 1035 records for A and CNAME entries.
        aRecords = lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            name: host: "${name}\tIN\tA\t${host.ipAddress}"
          ) staticHosts
        );

        hostCnameRecords = lib.concatStringsSep "\n" (
          lib.concatLists (
            lib.mapAttrsToList (
              name: host:
              map (alias: "${alias}\tIN\tCNAME\t${name}.${domain}.") (host.aliases or [ ])
            ) staticHosts
          )
        );

        externalCnameRecords = lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            alias: target:
            let
              fqTarget =
                if lib.hasSuffix "." target then
                  target
                else if lib.hasInfix "." target then
                  "${target}."
                else
                  "${target}.${domain}.";
            in
            "${alias}\tIN\tCNAME\t${fqTarget}"
          ) fleet.dns.externalAliases
        );

        sshfpCommands = lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            name: keyFile:
            ''
              ${pkgs.openssh}/bin/ssh-keygen -r ${lib.escapeShellArg "${name}.${domain}."} -f "${keyFile}"
            ''
          ) hostPublicKeys
        );

        dnsZoneFile = pkgs.runCommand "${domain}-zone" { } ''
          mkdir -p "$out"
          {
            cat <<'EOF'
$ORIGIN ${domain}.
$TTL 3600
@	IN	SOA	ns1.${domain}. hostmaster.${domain}. (
			1	; serial
			3600	; refresh
			600	; retry
			604800	; expire
			300	; minimum
		)
@	IN	NS	ns1.${domain}.
ns1	IN	A	${gateway}

; Host A records
${aRecords}

; Host and service CNAME aliases
${hostCnameRecords}
${externalCnameRecords}

; RFC 4255 / 6594 SSHFP records
EOF
            ${sshfpCommands}
          } > "$out/${domain}.zone"
        '';

        dnsSshfpRecords = pkgs.runCommand "dns-sshfp-records.json" {
          nativeBuildInputs = [ pkgs.jq pkgs.openssh ];
        } ''
          {
            ${lib.concatStringsSep "\n" (
              lib.mapAttrsToList (
                name: keyFile:
                ''
                  ssh-keygen -r ${lib.escapeShellArg "${name}.${domain}."} -f "${keyFile}" | \
                    while read -r owner _in _rr alg fptype fp; do
                      jq -n \
                        --arg host ${lib.escapeShellArg name} \
                        --arg fqdn "$owner" \
                        --argjson algorithm "$alg" \
                        --argjson fingerprintType "$fptype" \
                        --arg fingerprint "$fp" \
                        --arg record "$owner IN SSHFP $alg $fptype $fp" \
                        '{($host): [{$fqdn, $algorithm, $fingerprintType, $fingerprint, $record}]}'
                    done
                ''
              ) hostPublicKeys
            )}
          } | jq -s 'reduce .[] as $item ({}; reduce ($item | keys[]) as $k (.; .[$k] = ((.[$k] // []) + $item[$k])))' > "$out"
        '';

        routerZones = config.flake.nixosConfigurations.elitedesk.config.services.router.dnsZones;
        zoneStaticHosts = routerZones.${domain}.staticHosts;
        expectedIpHosts = lib.filterAttrs (_: h: (h.addresses.ip or null) != null) activeHosts;
      in
      {
        packages = {
          dns-zone-file = dnsZoneFile;
          dns-sshfp-records = dnsSshfpRecords;
        };

        checks.dns-zone-synthesis =
          # Every active host with an IP must appear in elitedesk's synthesized Technitium zone.
          assert lib.all (
            name:
            zoneStaticHosts ? ${name}
            && zoneStaticHosts.${name}.ipAddress == expectedIpHosts.${name}.addresses.ip
          ) (builtins.attrNames expectedIpHosts);
          assert zoneStaticHosts."@".ipAddress == gateway;
          assert zoneStaticHosts.${gatewayName}.ipAddress == gateway;
          assert builtins.elem "technitium" zoneStaticHosts.${gatewayName}.aliases;
          assert builtins.elem "homelab" zoneStaticHosts.${gatewayName}.aliases;
          assert builtins.elem "dns" zoneStaticHosts.${gatewayName}.aliases;
          assert routerZones.${domain}.aliases."nix-router" == "deepwatrcreatur.github.io";
          pkgs.runCommand "dns-zone-synthesis-check" {
            nativeBuildInputs = [
              pkgs.bind
              pkgs.jq
              pkgs.openssh
            ];
          } ''
            zone="${dnsZoneFile}/${domain}.zone"

            # 1. Validate RFC 1035 syntax of the synthesized zone file.
            named-checkzone ${lib.escapeShellArg domain} "$zone"

            # 2. Verify key inventory A records (including recent doorbell renames).
            grep -qE '^@	IN	A	10\.10\.10\.1$' "$zone"
            grep -qE '^router	IN	A	10\.10\.10\.1$' "$zone"
            grep -qE '^418doorbell	IN	A	10\.10\.10\.59$' "$zone"
            grep -qE '^420doorbell	IN	A	10\.10\.10\.60$' "$zone"
            grep -qE '^technitium	IN	CNAME	router\.${domain}\.$' "$zone"
            grep -qE '^ci	IN	CNAME	router\.${domain}\.$' "$zone"
            grep -qE '^buildbot	IN	CNAME	router\.${domain}\.$' "$zone"
            grep -qE '^dns	IN	CNAME	router\.${domain}\.$' "$zone"
            grep -qE '^nix-router	IN	CNAME	deepwatrcreatur\.github\.io\.$' "$zone"
            # The gateway name carries no SSHFP: the MASTER behind it changes.
            ! grep -qE '^router\.${domain}\. IN SSHFP' "$zone"

            # 3. Verify RFC 4255 (SHA-1) and RFC 6594 (SHA-256) SSHFP records for
            # both Clan-managed hosts and legacy-key hosts.
            for host in elitedesk lattitude phoenix emerald homeserver pve-strix pve-rog; do
              grep -qE "^''${host}\.${domain}\. IN SSHFP 4 1 [0-9a-f]{40}$" "$zone"
              grep -qE "^''${host}\.${domain}\. IN SSHFP 4 2 [0-9a-f]{64}$" "$zone"
              jq -e --arg h "$host" '.[$h] | length == 2' ${dnsSshfpRecords} >/dev/null
            done

            # 4. Cross-check one SSHFP record directly against ssh-keygen output.
            expected_fp="$(ssh-keygen -r "elitedesk.${domain}." -f ${../vars/per-machine/elitedesk/openssh/ssh.id_ed25519.pub/value} | grep 'SSHFP 4 2')"
            grep -qF "$expected_fp" "$zone"

            touch "$out"
          '';
      };
  };
}
