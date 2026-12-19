# WHY: the DSM VM only sees virtual disks; real disk health comes from
# pve-rog's smartctl exporter, and DSM's own SNMP covers volume space and pool
# state (nch-489m). Keep both wired into the edge router's Prometheus.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      hosts = config.homelab.hosts;
      cfg = config.flake.nixosConfigurations.elitedesk.config;
      jobs = cfg.services.prometheus.scrapeConfigs;
      job = name: lib.findFirst (j: j.job_name == name) null jobs;
      hostsIn = name: lib.concatMap (s: [ s.labels.host ]) ((job name).static_configs or [ ]);
      synology = job "snmp-synology";
      rules = lib.concatMapStrings builtins.readFile cfg.services.prometheus.ruleFiles;
      exporter =
        name: (config.flake.homeConfigurations."root@${name}".config.systemd.user.services.smartctl-exporter or { }).Service or { };
      rog = exporter "pve-rog";
    in
    {
      checks.storage-alerting =
        assert lib.assertMsg (synology != null) "elitedesk: snmp-synology scrape job missing";
        assert lib.elem hosts.synology-dsm.addresses.ip (lib.concatMap (s: s.targets) synology.static_configs);
        assert synology.params.module == [ "if_mib,synology" ];
        assert lib.assertMsg (synology.params.auth == [ "homelab_v2" ]) "elitedesk: snmp-synology must use homelab_v2 auth";
        assert lib.all (alert: lib.hasInfix ''"alert":"${alert}"'' rules) [
          "SynologyUnreachable"
          "SynologyVolumeAlmostFull"
          "SynologyStorageDegraded"
          "SynologySystemFailed"
          "DiskSmartFailed"
        ];
        assert lib.assertMsg (lib.elem "pve-rog" (hostsIn "fleet-smartctl")) "pve-rog missing from fleet-smartctl";
        # pve-strix is being retired for bare metal; no exporter there.
        assert !(lib.elem "pve-strix" (hostsIn "fleet-smartctl"));
        assert exporter "pve-strix" == { };
        # SECURITY: Proxmox's firewall is off; the unit itself must filter.
        assert rog.IPAddressDeny == "any";
        assert lib.hasInfix "--web.listen-address=${hosts.pve-rog.addresses.ip}:" (builtins.head rog.ExecStart);
        pkgs.runCommand "storage-alerting" { } "touch $out";
    };
}
