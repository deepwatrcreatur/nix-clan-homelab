# WHY: Emerald host composition as a Clan machine (MSI Tomahawk, desktop, Attic cache server,
# Tesla P40 GPU inference host, and developer workstation) (docs/emerald-migration.md#part-2).
{ den, inputs, ... }:
{
  den.aspects.emerald = {
    includes = with den.aspects; [
      nixos-base
      console-password
      nix-cache-auth
      home-manager-users
      host-diagnostics
      host-hardening
      linuxbrew
      desktop-media-players
      desktop-network-shares
      desktop-plasma
      hardware-amdgpu-power-saving
      synology-shares
      rclone-client
      workstation-herdr-mobile
      workstation-keyboards
      workstation-user-secrets
      orca-ide
      oxidezap
      rex
      loopyard-server
      t3code
      iperf3
      attic-server
      attic-observatory
      backup-copies
      inference-ollama
      inference-strata
      btrfs-snapper
      hardware-printer-phoenix-m477
      ci-buildbot-nix
      afo-fleet-pg-secret
      afo-incus-ci-profile
      afo-ci-worker
    ];

    nixos =
      { config, lib, pkgs, ... }:
      {
        system.stateVersion = "25.05";

        hardware.logitech.wireless = {
          enable = true;
          enableGraphical = true;
        };

        imports = [
          inputs.clan-core.inputs.disko.nixosModules.disko
          inputs.strata.nixosModules.default
          inputs.nix-omarchy-screen-mirroring.nixosModules.default
          inputs.nix-omarchy-iphone-mirror.nixosModules.default
          ../../machines/emerald/disko.nix
          ../../machines/emerald/hardware-configuration.nix
          ../../machines/emerald/networking.nix
        ];

        services.omarchy-screen-mirroring.enable = true;
        services.omarchy-iphone-mirror.enable = true;
        services.tailscale.enable = true;

        environment.systemPackages = with pkgs; [
          google-chrome
          firefox
          vivaldi
          flameshot
          (callPackage ../_packages/omasnap.nix { })
        ];

        programs.strata = {
          enable = true;
          defaultFileManager = true;
        };

        programs.nix-ld.enable = true;
        programs.linuxbrew = {
          enableSystemSetup = true;
          owner = "deepwatrcreatur";
        };

        users.users.deepwatrcreatur.linger = true;

        time.timeZone = "America/Toronto";
        i18n.defaultLocale = "en_CA.UTF-8";

        boot.loader.systemd-boot.enable = lib.mkDefault true;
        boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;

        # WHY: Newer kernel carries amdgpu Raphael (RDNA2 iGPU) ring-reset fixes;
        # kernel 6.18.63 deadlocked in amdgpu-reset-dev after a gfx_0.0.0 timeout.
        boot.kernelPackages = pkgs.linuxPackages_latest;

        # WHY: Chrome/Chromium GPU processes triggered repeated amdgpu UTCL2 SQC
        # page faults on Raphael iGPU, wedging kwin_wayland. Managed policies
        # disable GPU acceleration across both system and Home Manager launches;
        # Vivaldi reads /etc/vivaldi/policies rather than /etc/opt/chrome/policies.
        programs.chromium = {
          enable = true;
          extraOpts = {
            HardwareAccelerationModeEnabled = false;
          };
        };
        environment.etc."vivaldi/policies/managed/disable-gpu.json".text = builtins.toJSON {
          HardwareAccelerationModeEnabled = false;
        };

        # WHY: opt emerald into the heterogeneous Work Unit pool as a capped
        # 7950X3D burst Incus worker while keeping Buildbot for pure Nix CI
        # (docs/afo-ci-fleet.md, nch-p1gl). Incus requires nftables on NixOS.
        networking.nftables.enable = true;
        virtualisation.incus = {
          enable = true;
          preseed.storage_pools = [
            {
              name = "default";
              driver = "dir";
              config.source = "/var/lib/incus/storage-pools/default";
            }
          ];
        };
        users.users.deepwatrcreatur.extraGroups = [ "incus-admin" ];

        # WHY: Incus spawns CI guests under incus.service rather than inside
        # afo-worker-microvm.service's cgroup. On emerald Incus is CI-only, so
        # capping incus.service enforces the desktop CPU/memory budget across
        # all active guests. Also pass root-owned afo-fleet-pg/remote-dsn via
        # systemd LoadCredential so the shared Clan var stays identical on both
        # quartz and emerald.
        systemd.services =
          let
            remoteDsn = config.clan.core.vars.generators.afo-fleet-pg.files.remote-dsn.path;
            withDsnCred = {
              serviceConfig.LoadCredential = [ "remote-dsn:${remoteDsn}" ];
            };
          in
          {
            incus.serviceConfig = {
              CPUWeight = 20;
              MemoryHigh = "12G";
              MemoryMax = "16G";
            };
            afo-worker-wasm = withDsnCred;
            afo-worker-beam = withDsnCred;
            afo-worker-microvm = withDsnCred;
          };

        services.afo-worker.instances = {
          wasm = {
            dsnFile = "/run/credentials/afo-worker-wasm.service/remote-dsn";
            cpuWeight = 20;
            ramMb = 1024;
            maxSlots = 4;
          };
          beam = {
            dsnFile = "/run/credentials/afo-worker-beam.service/remote-dsn";
            cpuWeight = 20;
            ramMb = 1024;
            maxSlots = 2;
          };
          microvm = {
            dsnFile = "/run/credentials/afo-worker-microvm.service/remote-dsn";
            microvmDriver = "incus";
            extraGroups = [ "incus-admin" ];
            capabilities = [
              "x86_64-linux"
              "nixos-microvm"
              "incus-kvm"
              "cpu-fast"
              "ubuntu-noble"
            ];
            ramMb = 16384;
            maxSlots = 2;
            cpuWeight = 20;
            memoryHigh = "12G";
            memoryMax = "16G";
          };
        };
      };

    provides.deepwatrcreatur.includes = with den.aspects; [
      user-workstation-shell
      user-workstation-developer
      user-rom
      user-workstation-desktop
      user-workstation-plasma
    ];

    provides.deepwatrcreatur.homeManager.home.stateVersion = "25.11";
  };
}
