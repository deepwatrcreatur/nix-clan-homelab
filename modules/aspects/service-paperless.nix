# WHY: Paperless-NGX document management container stack aspect with Clan vars
# and host-side socat proxy on TCP 18000 (nch-sny.15).
{ config, ... }:
let
  gateway = config.homelab.gateway;
  paperless = config.homelab.webServices.paperless;
in
{
  den.aspects.service-paperless.nixos =
    { config, lib, pkgs, ... }:
    let
      containerBackup = import ../_nixos/container-backup.nix { inherit config lib pkgs; };
      hostProxy = import ../_nixos/container-host-proxy.nix { inherit pkgs; };
      vars = config.clan.core.vars.generators.paperless-secrets.files;
    in
    {
      clan.core.vars.generators.paperless-secrets = {
        files.db-password = {
          mode = "0440";
        };
        files.secret-key = {
          mode = "0400";
        };
        files.authentik-oidc = {
          mode = "0440";
        };

        prompts.db-password = {
          description = "Paperless DB password env file (POSTGRES_PASSWORD / PAPERLESS_DBPASS)";
          type = "multiline-hidden";
        };
        prompts.secret-key = {
          description = "Paperless secret key env file (PAPERLESS_SECRET_KEY=...)";
          type = "hidden";
        };
        prompts.authentik-oidc = {
          description = "Paperless Authentik OIDC env file (PAPERLESS_SOCIALACCOUNT_PROVIDERS=...)";
          type = "multiline-hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/db-password" "$out/db-password"
          cp "$prompts/secret-key" "$out/secret-key"
          cp "$prompts/authentik-oidc" "$out/authentik-oidc"
        '';
      };

      clan.core.state.paperless =
        let
          files = {
            name = "paperless";
            container = "paperless-ngx";
            dirs = [
              "/var/lib/paperless/data"
              "/var/lib/paperless/media"
            ];
          };
        in
        containerBackup.mkState {
          name = "paperless";
          # INVARIANT: the dump and the copy share one pause; otherwise a document
          # deleted in between is in the database without its file.
          backup = containerBackup.copyPaused (
            files
            // {
              whilePaused = containerBackup.dump {
                name = "paperless";
                container = "paperless-db";
                command = ''pg_dump -Fc -U "$POSTGRES_USER" "$POSTGRES_DB"'';
              };
            }
          );
          restore =
            containerBackup.restoreCopies files
            + containerBackup.loadDump {
              name = "paperless";
              container = "paperless-db";
              ready = ''pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"'';
              command = ''pg_restore --clean --if-exists --exit-on-error -U "$POSTGRES_USER" -d "$POSTGRES_DB"'';
            };
          stop = [ "paperless-ngx" ];
          alsoStart = [ "paperless-host-proxy.service" ];
        };

      services.containerStacks.paperless = {
        network = "paperless";

        secrets = {
          "db-password".path = vars.db-password.path;
          "authentik-oidc".path = vars.authentik-oidc.path;
        };

        containers = {
          paperless-ngx = {
            image = "ghcr.io/paperless-ngx/paperless-ngx:latest";
            # SECURITY: Set on paperless-ngx only so the Django secret key is not mounted into DB/Redis.
            environmentFiles = [ vars.secret-key.path ];
            volumes = [
              "/var/lib/paperless/data:/usr/src/paperless/data"
              "/var/lib/paperless/consume:/usr/src/paperless/consume"
              "/var/lib/paperless/media:/usr/src/paperless/media"
              "/var/lib/paperless/export:/usr/src/paperless/export"
            ];
            environment = {
              PAPERLESS_BIND_ADDR = "0.0.0.0";
              PAPERLESS_REDIS = "redis://paperless-redis:6379";
              PAPERLESS_DBENGINE = "postgresql";
              PAPERLESS_DBHOST = "paperless-db";
              PAPERLESS_DBNAME = "paperless_user";
              PAPERLESS_DBUSER = "paperless_user";
              PAPERLESS_TRUSTED_PROXIES = gateway;
              PAPERLESS_URL = paperless.url;
            };
            dependsOn = [
              "paperless-db"
              "paperless-redis"
            ];
          };

          paperless-db = {
            image = "postgres:15";
            volumes = [ "/var/lib/paperless/pgdata:/var/lib/postgresql/data" ];
            environment = {
              POSTGRES_DB = "paperless_user";
              POSTGRES_USER = "paperless_user";
            };
          };

          paperless-redis = {
            image = "redis:latest";
          };
        };

        directories = [
          {
            path = "/var/lib/paperless/consume";
            mode = "0777";
          }
          {
            path = "/var/lib/paperless/data";
            mode = "0777";
          }
          {
            path = "/var/lib/paperless/media";
            mode = "0777";
          }
          {
            path = "/var/lib/paperless/export";
            mode = "0777";
          }
          {
            path = "/var/lib/paperless/pgdata";
            mode = "0777";
          }
        ];

        firewall.allowedTCPPorts = [ 18000 ];
      };

      systemd.services.paperless-host-proxy = hostProxy.mkService {
        description = "Host-side Paperless proxy";
        containerName = "paperless-ngx";
        hostPort = paperless.port;
        containerPort = 8000;
      };
    };
}
