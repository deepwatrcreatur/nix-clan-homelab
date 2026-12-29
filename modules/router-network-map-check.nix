# WHY: a port on the network map stays "unknown" forever, with no error, when
# its switch is not scraped; and both routers must draw the same wiring.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      routers = lib.genAttrs [ "elitedesk" "router-backup" ] (name: config.flake.nixosConfigurations.${name}.config);
      topologyOf = cfg: cfg.services.router-dashboard.topology;
      inherit (topologyOf routers.elitedesk) nodes;
      job = lib.findFirst (j: j.job_name == "snmp-switches") null routers.elitedesk.services.prometheus.scrapeConfigs;
      targets = lib.concatMap (s: s.targets) job.static_configs;
      uplinks = lib.filterAttrs (_: node: node.uplink != null) nodes;
      # Switches whose port state the map reads, from either end of a cable.
      readSwitches = lib.unique (
        lib.concatLists (
          lib.mapAttrsToList (
            name: node:
            lib.optional (node.uplink.parentPort.ifIndex != null) node.uplink.node
            ++ lib.optional (node.uplink.ownPort.ifIndex != null) name
          ) uplinks
        )
      );
    in
    {
      checks.router-network-map =
        assert lib.assertMsg (lib.all (
          name: (topologyOf routers.${name}).observer == name && (topologyOf routers.${name}).nodes == nodes
        ) (lib.attrNames routers)) "Both routers must draw the same map, each from its own place.";
        assert lib.assertMsg (lib.all (
          name: lib.elem nodes.${name}.address targets
        ) readSwitches) "The network map reads ports of a switch that snmp-switches does not scrape.";
        pkgs.runCommand "router-network-map" { } "touch $out";
    };
}
