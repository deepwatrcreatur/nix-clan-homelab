{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      router = config.flake.nixosConfigurations.elitedesk.config;
      blackbox = builtins.fromJSON (builtins.readFile router.services.prometheus.exporters.blackbox.configFile);
      plexJob = lib.findFirst (j: j.job_name == "blackbox-plex") null router.services.prometheus.scrapeConfigs;
    in
    {
      # WHY: Plex on DSM sat on a corrupt library for weeks and then stayed
      # down for four days without an alert (docs/synology-plex.md).
      checks.plex-db-check =
        # INVARIANT: replacing the blackbox config keeps upstream's ICMP module,
        # which the access-point probes use.
        assert blackbox.modules.icmp.prober == "icmp";
        assert blackbox.modules.http_2xx.prober == "http";
        assert plexJob != null && plexJob.params.module == [ "http_2xx" ];
        pkgs.runCommand "plex-db-check"
          {
            nativeBuildInputs = [
              pkgs.shellcheck
              pkgs.coreutils
              pkgs.findutils
            ];
          }
          ''
            shellcheck ${../scripts/dsm/plex-db-check.sh} ${../checks/plex-db-check-test.sh}
            bash ${../checks/plex-db-check-test.sh} ${../scripts/dsm/plex-db-check.sh}
            touch $out
          '';
    };
}
