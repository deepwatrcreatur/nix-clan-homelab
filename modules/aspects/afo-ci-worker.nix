# WHY: Portable Den aspects wrapping agent-fleet-ops.nixosModules.worker and an
# isolated Incus CI sandbox profile so any NixOS host (quartz first, optionally
# emerald later with desktop caps, or an external cloud node) can join the
# heterogeneous Work Unit pool without duplicating host config (docs/afo-ci-fleet.md, nch-p1gl).
{ inputs, ... }:
{
  # Isolated NAT bridge + bounded Incus profile for disposable CI guests.
  # SECURITY: never bridges untrusted CI guests onto br-lan; security.nesting
  # stays false so unprivileged CI containers cannot escalate via nested pods.
  den.aspects.afo-incus-ci-profile.nixos =
    { lib, ... }:
    {
      virtualisation.incus.preseed = {
        networks = lib.mkAfter [
          {
            name = "afo-ci-br0";
            type = "bridge";
            config = {
              "ipv4.address" = "10.201.0.1/24";
              "ipv4.nat" = "true";
              "ipv6.address" = "none";
            };
          }
        ];

        profiles = lib.mkAfter [
          {
            name = "afo-ci-sandbox";
            description = "Isolated disposable CI sandbox profile (docs/afo-ci-fleet.md)";
            config = {
              "boot.autostart" = "false";
              "limits.cpu" = "4";
              "limits.memory" = "8GiB";
              "security.nesting" = "false";
              "security.secureboot" = "false";
            };
            devices = {
              root = {
                type = "disk";
                path = "/";
                pool = "default";
                size = "20GiB";
              };
              eth0 = {
                type = "nic";
                network = "afo-ci-br0";
                name = "eth0";
              };
            };
          }
        ];
      };
    };

  # Multi-runtime Work Unit worker aspect (Wasm pre-flight + BEAM + microVM CI).
  # Hosts override `dsn` / `dsnFile`, `capabilities`, `ramMb`, and `maxSlots`
  # to match their actual role (e.g. quartz always-on vs. emerald capped burst).
  den.aspects.afo-ci-worker.nixos =
    { lib, pkgs, ... }:
    let
      system = pkgs.stdenv.hostPlatform.system;
    in
    {
      imports = [ inputs.agent-fleet-ops.nixosModules.worker ];

      services.afo-worker.instances = {
        wasm = {
          enable = lib.mkDefault true;
          runtime = lib.mkDefault "wasm";
          capabilities = lib.mkDefault [
            system
            "wasm-component"
          ];
          ramMb = lib.mkDefault 1024;
          maxSlots = lib.mkDefault 4;
          cpuWeight = lib.mkDefault 40;
          memoryHigh = lib.mkDefault "1G";
          memoryMax = lib.mkDefault "2G";
        };

        beam = {
          enable = lib.mkDefault true;
          runtime = lib.mkDefault "beam";
          capabilities = lib.mkDefault [
            system
            "beam"
          ];
          ramMb = lib.mkDefault 1024;
          maxSlots = lib.mkDefault 2;
          cpuWeight = lib.mkDefault 40;
          memoryHigh = lib.mkDefault "1G";
          memoryMax = lib.mkDefault "2G";
        };

        microvm = {
          enable = lib.mkDefault true;
          runtime = lib.mkDefault "nixos-microvm";
          microvmDriver = lib.mkDefault "bwrap";
          capabilities = lib.mkDefault [
            system
            "nixos-microvm"
          ];
          ramMb = lib.mkDefault 8192;
          maxSlots = lib.mkDefault 2;
          cpuWeight = lib.mkDefault 20;
          memoryHigh = lib.mkDefault "8G";
          memoryMax = lib.mkDefault "12G";
        };
      };
    };
}
