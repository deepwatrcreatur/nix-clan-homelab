# WHY: LibreLinkUp to Nightscout glucose bridge container stack aspect with Clan vars (nch-sny.15).
{ ... }:
{
  den.aspects.service-librelinkup.nixos =
    { config, pkgs, ... }:
    let
      vars = config.clan.core.vars.generators.librelinkup-secrets.files;
    in
    {
      clan.core.vars.generators.librelinkup-secrets = {
        files.env = {
          mode = "0440";
        };

        prompts.env = {
          description = "LibreLinkUp credentials env file (LINK_UP_USERNAME, LINK_UP_PASSWORD, NIGHTSCOUT_API_TOKEN)";
          type = "multiline-hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/env" "$out/env"
        '';
      };

      services.containerStacks.librelinkup = {
        network = "nightscout";

        secrets = {
          "librelinkup-env".path = vars.env.path;
        };

        containers.librelinkup-bridge = {
          image = "timoschlueter/nightscout-librelink-up:latest";
          dependsOn = [ "nightscout" ];
          environment = {
            LINK_UP_REGION = "CA";
            LINK_UP_TIME_INTERVAL = "5";
            NIGHTSCOUT_URL = "nightscout.deepwatercreature.com";
            NIGHTSCOUT_DEVICE_NAME = "librelinkup-bridge";
            LOG_LEVEL = "info";
            RETRY_ATTEMPTS = "2";
            RETRY_INTERVAL_SECONDS = "30";
          };
        };
      };
    };
}
