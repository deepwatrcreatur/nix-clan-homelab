# WHY: Graylog 6.x + OpenSearch 2.x + MongoDB centralized syslog stack aspect with Clan vars (nch-sny.15).
{ ... }:
{
  den.aspects.service-graylog.nixos =
    { config, lib, pkgs, ... }:
    let
      containerBackup = import ../_nixos/container-backup.nix { inherit config lib pkgs; };
      vars = config.clan.core.vars.generators.graylog-secrets.files;
    in
    {
      clan.core.vars.generators.graylog-secrets = {
        files.env = {
          mode = "0440";
        };

        prompts.env = {
          description = "Graylog env file (GRAYLOG_PASSWORD_SECRET, GRAYLOG_ROOT_PASSWORD_SHA2)";
          type = "multiline-hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/env" "$out/env"
        '';
      };

      clan.core.state.graylog = containerBackup.mkState {
        name = "graylog";
        # Settings only (inputs, streams, users); log messages in OpenSearch expire
        # anyway and are not backed up.
        backup = containerBackup.dump {
          name = "graylog";
          container = "mongodb";
          command = "mongodump --quiet --archive --gzip --db graylog";
        };
        restore = containerBackup.loadDump {
          name = "graylog";
          container = "mongodb";
          ready = "mongosh --quiet --eval 'db.runCommand({ ping: 1 })'";
          command = "mongorestore --quiet --archive --gzip --drop";
        };
        stop = [ "graylog" ];
      };

      services.containerStacks.graylog = {
        network = "graylog";

        secrets = {
          "graylog-env".path = vars.env.path;
        };

        containers = {
          mongodb = {
            image = "mongo:6.0";
            volumes = [
              "/var/lib/graylog/mongodb:/data/db"
            ];
          };

          opensearch = {
            image = "opensearchproject/opensearch:2.15.0";
            volumes = [
              "/var/lib/graylog/opensearch:/usr/share/opensearch/data"
            ];
            environment = {
              "discovery.type" = "single-node";
              "DISABLE_SECURITY_PLUGIN" = "true";
              "OPENSEARCH_JAVA_OPTS" = "-Xms512m -Xmx512m";
            };
            extraOptions = [
              "--ulimit=nofile=65536:65536"
            ];
          };

          graylog = {
            image = "graylog/graylog:6.1";
            dependsOn = [
              "mongodb"
              "opensearch"
            ];
            ports = [
              "9000:9000"
              "1514:1514/udp"
            ];
            volumes = [
              "/var/lib/graylog/data:/usr/share/graylog/data/data"
              "/var/lib/graylog/journal:/usr/share/graylog/data/journal"
            ];
            environment = {
              GRAYLOG_DATA_DIR = "/usr/share/graylog/data/data";
              GRAYLOG_MESSAGE_JOURNAL_DIR = "/usr/share/graylog/data/journal";
              GRAYLOG_HTTP_BIND_ADDRESS = "0.0.0.0:9000";
              GRAYLOG_HTTP_EXTERNAL_URI = "https://graylog.deepwatercreature.com/";
              GRAYLOG_MONGODB_URI = "mongodb://mongodb:27017/graylog";
              GRAYLOG_ELASTICSEARCH_HOSTS = "http://opensearch:9200";
              GRAYLOG_SERVER_JAVA_OPTS = "-Xms1g -Xmx1g";
            };
          };
        };

        directories = [
          {
            path = "/var/lib/graylog/mongodb";
            mode = "0755";
          }
          {
            path = "/var/lib/graylog/opensearch";
            mode = "0777";
            user = "1000";
          }
          {
            path = "/var/lib/graylog/data";
            mode = "0777";
          }
          {
            path = "/var/lib/graylog/journal";
            mode = "0777";
          }
        ];

        firewall = {
          allowedTCPPorts = [ 9000 ];
          allowedUDPPorts = [ 1514 ];
        };
      };
    };
}
