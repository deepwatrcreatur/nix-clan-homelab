# WHY: Composable Den aspect wrapping the portable upstream
# agent-fleet-ops.nixosModules.control-plane (pgwire + jsonb placement ledger,
# Ed25519/iroh NodeId receipt schema, and periodic expired-lease reclamation)
# plus shared Clan-vars credentials for remote fleet workers (docs/afo-ci-fleet.md, nch-p1gl).
{
  config,
  inputs,
  ...
}:
let
  quartzIp = config.homelab.hosts.quartz.addresses.ip;
  emeraldIp = config.homelab.hosts.emerald.addresses.ip;
in
{
  # Shared, prompt-free Clan vars generator for the control-plane PostgreSQL
  # role password and remote worker DSN. Imported by both the control plane
  # (quartz) and remote worker nodes (emerald).
  den.aspects.afo-fleet-pg-secret.nixos =
    { lib, pkgs, ... }:
    {
      clan.core.vars.generators.afo-fleet-pg = {
        share = true;
        # WHY: keep generation shared across control-plane and remote-worker hosts,
        # but default deploy = false so sops-install-secrets never tries to chown
        # a file to a Unix user that only exists on the other role (e.g. emerald
        # has no `postgres`, quartz has no `afo-worker`).
        files.pg-password = {
          deploy = lib.mkDefault false;
          owner = "postgres";
          group = "postgres";
          mode = "0400";
        };
        files.remote-dsn = {
          deploy = lib.mkDefault false;
          owner = "afo-worker";
          group = "afo-worker";
          mode = "0400";
        };
        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          # INVARIANT: strictly alphanumeric so the value is safe in both a
          # PostgreSQL URI and a single-quoted SQL password literal.
          pw="$(head -c 4096 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 32)"
          printf '%s\n' "$pw" > "$out/pg-password"
          printf 'postgresql://afo:%s@%s:5432/afo\n' "$pw" ${quartzIp} > "$out/remote-dsn"
        '';
      };
    };

  den.aspects.afo-control-plane = {
    includes = [ ];
    nixos =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.services.afo-control-plane;
        passFile = config.clan.core.vars.generators.afo-fleet-pg.files.pg-password.path;
        setRolePass = pkgs.writeShellApplication {
          name = "afo-control-plane-role-pass";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.postgresql
          ];
          text = ''
            set -euo pipefail
            if [ ! -s ${lib.escapeShellArg passFile} ]; then
              echo "afo-control-plane-role-pass: missing password file ${passFile}" >&2
              exit 1
            fi
            # SECURITY: pipe SQL over stdin so the password never appears in /proc/<pid>/cmdline.
            {
              printf "ALTER ROLE %s WITH LOGIN PASSWORD '" ${lib.escapeShellArg cfg.databaseUser}
              tr -d '\r\n' < ${lib.escapeShellArg passFile}
              printf "';\n"
            } | psql -X -v ON_ERROR_STOP=1 --dbname=${lib.escapeShellArg cfg.databaseName} >/dev/null
          '';
        };
      in
      {
        imports = [ inputs.agent-fleet-ops.nixosModules.control-plane ];

        clan.core.vars.generators.afo-fleet-pg.files.pg-password.deploy = true;

        services.afo-control-plane = {
          enable = lib.mkDefault true;
          # INVARIANT: NixOS postgresql.ensureUsers with ensureDBOwnership = true
          # requires databaseName == databaseUser.
          databaseName = lib.mkDefault "afo";
          databaseUser = lib.mkDefault "afo";
          enablePostgresql = lib.mkDefault true;
          enableNodeAuth = lib.mkDefault true;
          reclaimInterval = lib.mkDefault "1min";
        };

        # SECURITY: bind PostgreSQL only to loopback + quartz's LAN IP, require
        # scram-sha-256 strictly from authorized worker IPs, and restrict TCP 5432
        # at the nftables firewall to emerald rather than opening it to the LAN.
        services.postgresql = {
          enableTCPIP = lib.mkDefault true;
          # WHY: NixOS postgresql.nix sets `listen_addresses = mkIf enableTCPIP "*"`
          # at default priority (100); mkOverride 90 beats that while still letting a
          # host override with mkForce if needed.
          settings.listen_addresses = lib.mkOverride 90 "127.0.0.1,${quartzIp}";
          authentication = lib.mkAfter ''
            host ${cfg.databaseName} ${cfg.databaseUser} ${emeraldIp}/32 scram-sha-256
          '';
        };

        networking.firewall.extraInputRules = lib.mkAfter ''
          ip saddr ${emeraldIp} tcp dport 5432 accept
        '';

        systemd.services.afo-control-plane-role-pass = {
          description = "Sync agent-fleet-ops PostgreSQL role password from Clan vars";
          wantedBy = [ "multi-user.target" ];
          after = [ "afo-control-plane-init.service" ];
          requires = [ "afo-control-plane-init.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
            Group = "postgres";
            ExecStart = lib.getExe setRolePass;
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
          };
        };
      };
  };
}
