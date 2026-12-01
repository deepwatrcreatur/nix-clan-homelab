# WHY: Aruba Instant On cloud portal Prometheus exporter aspect with Clan vars
# for homeserver (nch-sny.16).
{ ... }:
{
  den.aspects.service-aruba-instant-on.nixos =
    { config, pkgs, ... }:
    let
      exporterScript = pkgs.writers.writePython3Bin "aruba-instant-on-exporter" {
        libraries = with pkgs.python3Packages; [
          requests
          prometheus-client
        ];
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ../../scripts/aruba-instant-on-exporter.py);

      credsFile = config.clan.core.vars.generators.aruba-instant-on-credentials.files.env.path;
    in
    {
      clan.core.vars.generators.aruba-instant-on-credentials = {
        files.env = {
          mode = "0400";
        };

        prompts.env = {
          description = "Aruba Instant On credentials env file (AIO_USERNAME=..., AIO_PASSWORD=...)";
          type = "multiline-hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/env" "$out/env"
        '';
      };

      networking.firewall.allowedTCPPorts = [ 9590 ];

      systemd.services.aruba-instant-on-exporter = {
        description = "Aruba Instant On Cloud Portal Prometheus Exporter";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];

        environment = {
          AIO_EXPORTER_PORT = "9590";
          AIO_SCRAPE_INTERVAL = "60";
        };

        serviceConfig = {
          ExecStart = "${exporterScript}/bin/aruba-instant-on-exporter";
          Restart = "always";
          RestartSec = "10s";
          DynamicUser = true;
          EnvironmentFile = credsFile;

          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          CapabilityBoundingSet = "";
        };
      };
    };
}
