# WHY: Portable Den aspects wrapping agent-fleet-ops.nixosModules.worker and
# operator-enforced Incus CI sandbox profiles (`afo-offline` + `afo-host`) so
# any NixOS host (quartz always-on, emerald burst, or an external cloud node)
# can join the heterogeneous Work Unit pool cleanly (docs/afo-ci-fleet.md, nch-p1gl).
{ inputs, ... }:
{
  # Operator-enforced Incus profiles matching afo/microvm_runner.py's network policy:
  # - `afo-offline` (network="none", default): NO network interface device at all.
  # - `afo-host` (network="host", explicit opt-in): isolated NAT bridge `afo-ci-br0`
  #   only (never bridged onto br-lan).
  # SECURITY: security.nesting=false and boot.autostart=false on both profiles.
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
            name = "afo-offline";
            description = "Offline disposable CI sandbox profile (no NIC; docs/afo-ci-fleet.md)";
            config = {
              "boot.autostart" = "false";
              "limits.cpu" = "4";
              "limits.cpu.priority" = "2";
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
            };
          }
          {
            name = "afo-host";
            description = "NAT-isolated disposable CI sandbox profile (afo-ci-br0; docs/afo-ci-fleet.md)";
            config = {
              "boot.autostart" = "false";
              "limits.cpu" = "4";
              "limits.cpu.priority" = "2";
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
  # to match their role (e.g. quartz always-on vs. emerald desktop-capped burst).
  den.aspects.afo-ci-worker.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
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

      # WHY: pin operator network-policy Incus profile names explicitly so
      # afo-microvm-worker enforces the declared afo-offline / afo-host profiles,
      # put the host's matching incus client on PATH when Incus is enabled, and
      # place ephemeral workspace copies in a host-visible CacheDirectory so
      # incusd (outside this unit's PrivateTmp namespace) can mount them without
      # consuming tmpfs RAM against MemoryMax.
      systemd.services.afo-worker-microvm = lib.mkIf (config.services.afo-worker.instances.microvm.enable or false) {
        environment = {
          AFO_INCUS_NONE_PROFILE = lib.mkDefault "afo-offline";
          AFO_INCUS_HOST_PROFILE = lib.mkDefault "afo-host";
          TMPDIR = lib.mkDefault "/var/cache/afo-worker-microvm";
        };
        path = lib.optionals config.virtualisation.incus.enable [ config.virtualisation.incus.package ];
        serviceConfig = {
          CacheDirectory = "afo-worker-microvm";
          CacheDirectoryMode = "0750";
        };
      };
    };
}
