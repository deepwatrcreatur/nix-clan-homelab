# WHY: Nightscout CGM remote monitoring container stack aspect with Clan vars
# and host-side socat proxy on TCP 11337 (nch-sny.15).
{ ... }:
{
  den.aspects.service-nightscout.nixos =
    { config, lib, pkgs, ... }:
    let
      containerBackup = import ../_nixos/container-backup.nix { inherit config lib pkgs; };
      hostProxy = import ../_nixos/container-host-proxy.nix { inherit pkgs; };
      vars = config.clan.core.vars.generators.nightscout-secrets.files;
    in
    {
      clan.core.vars.generators.nightscout-secrets = {
        files.api-secret = {
          mode = "0440";
        };

        prompts.api-secret = {
          description = "Nightscout API_SECRET env file (API_SECRET=...)";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/api-secret" "$out/api-secret"
        '';
      };

      clan.core.state.nightscout = containerBackup.mkState {
        name = "nightscout";
        backup = containerBackup.dump {
          name = "nightscout";
          container = "nightscout-mongo";
          command = "mongodump --quiet --archive --gzip --db nightscout";
        };
        restore = containerBackup.loadDump {
          name = "nightscout";
          container = "nightscout-mongo";
          ready = "mongo --quiet --eval 'db.runCommand({ ping: 1 })'";
          command = "mongorestore --quiet --archive --gzip --drop";
        };
        stop = [ "nightscout" ];
        alsoStart = [
          "nightscout-host-proxy.service"
          "podman-librelinkup-bridge.service"
        ];
      };

      services.containerStacks.nightscout = {
        network = "nightscout";

        secrets = {
          "api-secret".path = vars.api-secret.path;
        };

        containers = {
          nightscout = {
            image = "nightscout/cgm-remote-monitor:latest";
            dependsOn = [ "nightscout-mongo" ];
            environment = {
              MONGO_CONNECTION = "mongodb://nightscout-mongo:27017/nightscout";
              NODE_ENV = "production";
              HOSTNAME = "0.0.0.0";
              PORT = "1337";
              DISPLAY_UNITS = "mg/dl";
              TIME_FORMAT = "12";
              ENABLE = "careportal basal iob cob bwp cage sage iage bage pump openaps loop override";
              BASE_URL = "https://nightscout.deepwatercreature.com";
              AUTH_DEFAULT_ROLES = "denied";
            };
          };

          nightscout-mongo = {
            image = "mongo:4.4";
            volumes = [
              "/var/lib/nightscout/mongo:/data/db"
            ];
          };
        };

        directories = [
          {
            path = "/var/lib/nightscout/mongo";
            mode = "0755";
          }
        ];

        firewall.allowedTCPPorts = [ 11337 ];
      };

      systemd.services.nightscout-host-proxy = hostProxy.mkService {
        description = "Host-side Nightscout proxy";
        containerName = "nightscout";
        hostPort = 11337;
        containerPort = 1337;
      };
    };
}
