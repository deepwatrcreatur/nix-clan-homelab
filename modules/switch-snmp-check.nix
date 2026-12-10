# WHY: switch port counters are how LAN loops get located (the 2026-12-07
# loop, nch-ku2); keep every SNMP-polled switch in the edge router's
# snmp-switches job.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      hosts = config.homelab.hosts;
      cfg = config.flake.nixosConfigurations.elitedesk.config;
      job = lib.findFirst (j: j.job_name == "snmp-switches") null cfg.services.prometheus.scrapeConfigs;
      targets = lib.concatMap (s: s.targets) (job.static_configs or [ ]);
    in
    {
      checks.switch-snmp =
        assert lib.assertMsg (job != null) "elitedesk: snmp-switches scrape job missing";
        assert lib.all (name: lib.elem hosts.${name}.addresses.ip targets) [
          "sw-main"
          "sw-yuanley-ys100-0008ms"
          "sw-hp-2910al-48g-poe"
          "sw-cisco-sg300-52p"
          "sw-linksys-srw224p"
        ];
        pkgs.runCommand "switch-snmp" { } "touch $out";
    };
}
