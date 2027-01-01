# Evaluates the reusable Den aspects (afo-control-plane, afo-incus-ci-profile,
# afo-ci-worker) on a synthetic NixOS candidate host without activating any
# live homelab machine (nch-p1gl, docs/afo-ci-fleet.md).
{
  config,
  den,
  lib,
  ...
}:
let
  name = "afo-fleet-eval";
  destination = [
    "legacyPackages"
    "x86_64-linux"
    name
  ];
in
{
  den.hosts.x86_64-linux.${name} = {
    intoAttr = destination;
  };

  den.aspects.${name} = {
    includes = with den.aspects; [
      afo-control-plane
      afo-incus-ci-profile
      afo-ci-worker
    ];
    nixos = {
      boot.loader.grub.enable = false;
      fileSystems."/" = {
        device = "/dev/vda";
        fsType = "ext4";
      };
      system.stateVersion = "26.05";
      virtualisation.incus.enable = true;

      services.afo-worker.instances = {
        wasm.dsn = "postgresql:///afo_control?host=/run/postgresql";
        beam.dsn = "postgresql:///afo_control?host=/run/postgresql";
        microvm = {
          dsn = "postgresql:///afo_control?host=/run/postgresql";
          microvmDriver = "incus";
          extraGroups = [ "incus-admin" ];
        };
      };
    };
  };

  perSystem =
    { pkgs, ... }:
    let
      host = lib.getAttrFromPath destination config.flake;
      cfg = host.config;
      svcs = cfg.systemd.services;
      timers = cfg.systemd.timers;
      profiles = cfg.virtualisation.incus.preseed.profiles;
      networks = cfg.virtualisation.incus.preseed.networks;
      ciProfile = lib.findFirst (p: p.name == "afo-ci-sandbox") null profiles;
      ciNet = lib.findFirst (n: n.name == "afo-ci-br0") null networks;
    in
    {
      checks.afo-fleet-aspects =
        assert cfg.services.postgresql.enable;
        assert svcs ? afo-control-plane-init;
        assert timers ? afo-lease-reclaim;
        assert svcs ? afo-worker-wasm;
        assert svcs ? afo-worker-beam;
        assert svcs ? afo-worker-microvm;
        assert svcs.afo-worker-microvm.serviceConfig.MemoryMax == "12G";
        assert svcs.afo-worker-microvm.serviceConfig.CPUWeight == 20;
        assert ciProfile != null && ciProfile.config."security.nesting" == "false";
        assert ciProfile.config."boot.autostart" == "false";
        assert ciNet != null && ciNet.config."ipv4.nat" == "true";
        pkgs.runCommand "afo-fleet-aspects" { } ''
          test -x ${svcs.afo-control-plane-init.serviceConfig.ExecStart}
          test -x ${svcs.afo-worker-wasm.serviceConfig.ExecStart}
          test -x ${svcs.afo-worker-beam.serviceConfig.ExecStart}
          test -x ${svcs.afo-worker-microvm.serviceConfig.ExecStart}
          touch "$out"
        '';
    };
}
