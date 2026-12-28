# WHY: Attic binary cache server aspect with atticd, attic-init, nixbuilder user,
# and storage under /var/lib/atticd (docs/emerald-migration.md#part-2).
{ ... }:
{
  den.aspects.attic-server.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # INVARIANT: Reference the runtime Clan var via token-file so the admin token
      # never appears in process argv (/proc/<pid>/cmdline) or a world-readable config file.
      atticInitConfigDir = pkgs.writeTextDir "attic/config.toml" ''
        default-server = "local"

        [servers.local]
        # WHY: attic-init runs on the server itself early in boot, before LAN DNS can
        # resolve attic-cache; use loopback so the first start does not fail.
        endpoint = "http://127.0.0.1:5001"
        token-file = "${config.clan.core.vars.generators.attic-server.files.server-token.path}"
      '';
    in
    {
      clan.core.vars.generators.attic-server = {
        files.jwt-secret = { };
        files.server-token = { };
        prompts.jwt-secret = {
          description = "Attic server RS256 JWT secret (base64 private key)";
          type = "multiline-hidden";
        };
        prompts.server-token = {
          description = "Attic server administrative client token";
          type = "hidden";
        };
        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/jwt-secret" "$out/jwt-secret"
          cp "$prompts/server-token" "$out/server-token"
        '';
      };

      services.atticd = {
        enable = true;
        environmentFile = "/etc/atticd.env";
        settings = {
          listen = "[::]:5001";
          api-endpoint = "http://attic-cache:5001/";
          database.url = "sqlite:///var/lib/atticd/server.db?mode=rwc";
          storage = {
            type = "local";
            path = "/var/lib/atticd/storage";
          };
          compression.type = "zstd";
          garbage-collection = {
            interval = "12 hours";
            default-retention-period = "7 days";
          };
          chunking = {
            nar-size-threshold = 64 * 1024;
            min-size = 16 * 1024;
            avg-size = 64 * 1024;
            max-size = 256 * 1024;
          };
        };
      };

      systemd.services.atticd.serviceConfig.Environment = [
        "ATTIC_SERVER_API_ENDPOINT=http://attic-cache:5001/"
      ];

      systemd.services.atticd-env = {
        description = "Create atticd environment file";
        wantedBy = [ "multi-user.target" ];
        before = [ "atticd.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          JWT_PATH="${config.clan.core.vars.generators.attic-server.files.jwt-secret.path}"
          if [[ ! -s "$JWT_PATH" ]]; then
            echo "Error: attic-server/jwt-secret not found or empty at $JWT_PATH"
            exit 1
          fi
          JWT_SECRET=$(cat "$JWT_PATH")
          echo "ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=$JWT_SECRET" > /etc/atticd.env
          chmod 600 /etc/atticd.env
        '';
      };

      systemd.services.attic-init = {
        description = "Initialize Attic cache";
        wantedBy = [ "multi-user.target" ];
        after = [ "atticd.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = "10";
        };
        script = ''
          for i in {1..60}; do
            if ${pkgs.curl}/bin/curl -s -f http://localhost:5001/; then
              break
            fi
            sleep 1
          done

          TOKEN_PATH="${config.clan.core.vars.generators.attic-server.files.server-token.path}"
          if ! ${pkgs.coreutils}/bin/test -s "$TOKEN_PATH"; then
            echo "Error: attic-server/server-token not found or empty at $TOKEN_PATH" >&2
            exit 1
          fi

          export XDG_CONFIG_HOME="${atticInitConfigDir}"

          if ! ${pkgs.attic-client}/bin/attic cache info cache-local 2>/dev/null; then
            ${pkgs.attic-client}/bin/attic cache create cache-local
          fi
          ${pkgs.attic-client}/bin/attic cache configure cache-local \
            --public \
            --upstream-cache-key-name cache.nixos.org-1 || true

          # SECURITY: separate private cache with its own signing key for PR and
          # feature-branch CI builds (nch-sny.125); fleet hosts never trust it.
          if ! ${pkgs.attic-client}/bin/attic cache info cache-untrusted 2>/dev/null; then
            ${pkgs.attic-client}/bin/attic cache create cache-untrusted
          fi
          ${pkgs.attic-client}/bin/attic cache configure cache-untrusted \
            --private \
            --retention-period "3 days" \
            --upstream-cache-key-name cache.nixos.org-1 || true
        '';
      };

      networking.firewall.allowedTCPPorts = [ 5001 ];

      users.users.atticd = {
        isSystemUser = true;
        group = "atticd";
      };
      users.groups.atticd = { };

      users.users.nixbuilder = {
        isSystemUser = true;
        group = "nixbuilder";
        home = "/var/lib/nixbuilder";
        createHome = true;
        shell = pkgs.bash;
      };
      users.groups.nixbuilder = { };

      # WHY: Allow remote builds from remote-builder-client hosts (e.g. lattitude, phoenix)
      users.users.deepwatrcreatur.openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBZML6mOtZHRUmxNkIcv32q3kbBXMiOsQXyFzrWcUL4P nix-remote-builder"
      ];

      nix.settings = {
        builders-use-substitutes = true;
        trusted-users = [
          "root"
          "@wheel"
          "nixbuilder"
        ];
      };

      nix.gc = {
        automatic = true;
        dates = "daily";
        options = "--delete-older-than 3d";
      };

      services.journald.extraConfig = ''
        SystemMaxUse=2G
        MaxRetentionSec=1month
      '';

      systemd.tmpfiles.rules = [
        "d /etc/attic 0755 atticd atticd -"
      ];

      environment.etc."attic/config.toml" = {
        text = "";
        user = "atticd";
        group = "atticd";
        mode = "0644";
      };
    };
}
