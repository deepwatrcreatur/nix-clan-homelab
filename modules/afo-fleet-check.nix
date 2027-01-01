# Verifies the portable Den aspects (afo-control-plane, afo-incus-ci-profile,
# afo-ci-worker) as wired into quartz (control plane + primary Incus worker)
# and emerald (capped 7950X3D Incus burst worker) (nch-p1gl, docs/afo-ci-fleet.md).
{
  config,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
    let
      quartz = config.flake.nixosConfigurations.quartz.config;
      emerald = config.flake.nixosConfigurations.emerald.config;
      emeraldIp = config.homelab.hosts.emerald.addresses.ip;
      quartzIp = config.homelab.hosts.quartz.addresses.ip;

      findByName = name: list: lib.findFirst (x: x.name == name) null list;

      qOffline = findByName "afo-offline" quartz.virtualisation.incus.preseed.profiles;
      qHost = findByName "afo-host" quartz.virtualisation.incus.preseed.profiles;
      qNet = findByName "afo-ci-br0" quartz.virtualisation.incus.preseed.networks;

      eOffline = findByName "afo-offline" emerald.virtualisation.incus.preseed.profiles;
      eHost = findByName "afo-host" emerald.virtualisation.incus.preseed.profiles;
      eNet = findByName "afo-ci-br0" emerald.virtualisation.incus.preseed.networks;
    in
    {
      checks.afo-fleet-aspects =
        # quartz: control plane + local Unix-socket workers + Incus CI profiles
        assert quartz.services.postgresql.enable;
        assert quartz.services.postgresql.settings.listen_addresses == "127.0.0.1,${quartzIp}";
        assert lib.hasInfix "ip saddr ${emeraldIp} tcp dport 5432 accept" quartz.networking.firewall.extraInputRules;
        assert quartz.systemd.services ? afo-control-plane-init;
        assert quartz.systemd.services ? afo-control-plane-role-pass;
        assert quartz.systemd.timers ? afo-lease-reclaim;
        assert quartz.systemd.services ? afo-worker-wasm;
        assert quartz.systemd.services ? afo-worker-beam;
        assert quartz.systemd.services ? afo-worker-microvm;
        assert quartz.systemd.services.afo-worker-microvm.serviceConfig.User == "afo";
        assert lib.elem "incus-admin" quartz.users.users.afo.extraGroups;
        assert lib.elem quartz.virtualisation.incus.package quartz.systemd.services.afo-worker-microvm.path;
        assert quartz.systemd.services.afo-worker-microvm.environment.AFO_INCUS_NONE_PROFILE == "afo-offline";
        assert quartz.systemd.services.afo-worker-microvm.environment.AFO_INCUS_HOST_PROFILE == "afo-host";
        assert quartz.systemd.services.afo-worker-microvm.environment.TMPDIR == "/var/cache/afo-worker-microvm";
        assert quartz.systemd.services.afo-worker-microvm.serviceConfig.CacheDirectory == "afo-worker-microvm";
        assert quartz.clan.core.vars.generators.afo-fleet-pg.files.pg-password.owner == "root";
        assert quartz.clan.core.vars.generators.afo-fleet-pg.files.remote-dsn.owner == "root";
        assert lib.elem
          "pg-password:${quartz.clan.core.vars.generators.afo-fleet-pg.files.pg-password.path}"
          (quartz.systemd.services.afo-control-plane-role-pass.serviceConfig.LoadCredential or [ ]);
        assert qOffline != null && !(qOffline.devices ? eth0) && qOffline.config."security.nesting" == "false";
        assert qHost != null && qHost.devices.eth0.network == "afo-ci-br0" && qHost.config."security.nesting" == "false";
        assert qNet != null && qNet.config."ipv4.nat" == "true";

        # emerald: capped 7950X3D Incus burst worker using Clan-vars dsnFile (no inline secret)
        assert emerald.networking.nftables.enable;
        assert emerald.virtualisation.incus.enable;
        assert !(emerald.services.afo-control-plane.enable or false);
        assert emerald.systemd.services ? afo-worker-wasm;
        assert emerald.systemd.services ? afo-worker-beam;
        assert emerald.systemd.services ? afo-worker-microvm;
        assert emerald.services.afo-worker.instances.microvm.dsn == null;
        assert emerald.services.afo-worker.instances.microvm.dsnFile != null;
        assert emerald.services.afo-worker.instances.microvm.maxSlots == 2;
        assert emerald.systemd.services.afo-worker-microvm.serviceConfig.MemoryMax == "16G";
        assert emerald.systemd.services.afo-worker-microvm.serviceConfig.CPUWeight == 20;
        assert emerald.systemd.services.incus.serviceConfig.CPUWeight == 20;
        assert emerald.systemd.services.incus.serviceConfig.MemoryHigh == "12G";
        assert emerald.systemd.services.incus.serviceConfig.MemoryMax == "16G";
        assert lib.elem "incus-admin" emerald.users.users.afo-worker.extraGroups;
        assert lib.elem emerald.virtualisation.incus.package emerald.systemd.services.afo-worker-microvm.path;
        assert emerald.systemd.services.afo-worker-microvm.environment.AFO_INCUS_NONE_PROFILE == "afo-offline";
        assert emerald.systemd.services.afo-worker-microvm.environment.AFO_INCUS_HOST_PROFILE == "afo-host";
        assert emerald.systemd.services.afo-worker-microvm.environment.TMPDIR == "/var/cache/afo-worker-microvm";
        assert emerald.systemd.services.afo-worker-microvm.serviceConfig.CacheDirectory == "afo-worker-microvm";
        assert emerald.clan.core.vars.generators.afo-fleet-pg.files.pg-password.owner == "root";
        assert emerald.clan.core.vars.generators.afo-fleet-pg.files.remote-dsn.owner == "root";
        assert lib.elem
          "remote-dsn:${emerald.clan.core.vars.generators.afo-fleet-pg.files.remote-dsn.path}"
          (emerald.systemd.services.afo-worker-microvm.serviceConfig.LoadCredential or [ ]);
        assert emerald.services.afo-worker.instances.microvm.dsnFile == "/run/credentials/afo-worker-microvm.service/remote-dsn";
        assert eOffline != null && !(eOffline.devices ? eth0) && eOffline.config."security.nesting" == "false" && eOffline.config."limits.cpu.priority" == "2";
        assert eHost != null && eHost.devices.eth0.network == "afo-ci-br0" && eHost.config."security.nesting" == "false" && eHost.config."limits.cpu.priority" == "2";
        assert eNet != null && eNet.config."ipv4.nat" == "true";

        pkgs.runCommand "afo-fleet-aspects" { } ''
          test -x ${quartz.systemd.services.afo-control-plane-init.serviceConfig.ExecStart}
          test -x ${quartz.systemd.services.afo-control-plane-role-pass.serviceConfig.ExecStart}
          test -x ${quartz.systemd.services.afo-worker-microvm.serviceConfig.ExecStart}
          test -x ${emerald.systemd.services.afo-worker-microvm.serviceConfig.ExecStart}
          touch "$out"
        '';
    };
}
