# WHY: Isolated NixCI safe worker module for emerald, loaded only through
# ./nix-ci-worker so the main flake stays free of the private NorfairKing/nix-ci
# input while reusing emerald's Clan var for the worker private key.
{ nix-ci }:
{ config, ... }:
let
  workerKeyPath = config.clan.core.vars.generators.nix-ci-worker.files.worker-private-key.path;
in
{
  imports = [ nix-ci.nixosModules.x86_64-linux.worker ];

  services.nix-ci.production.worker = {
    enable = true;
    workers.emerald-worker-1 = {
      # SECURITY: Run each tenant in a guest VM and wipe its disk after every
      # stop so no build output or tenant state carries over.
      auto-wipe = true;
      worker-count = 1;

      # SECURITY: Block the guest VM from reaching the home LAN while allowing
      # public cache and repo access.
      local-network = "10.10.0.0/16";

      virtualisation = {
        cores = 12;
        memorySize = 48 * 1024;
        diskSize = 256 * 1024;
        sharedDirectories.nix-ci-credentials = {
          source = "/run/credentials/nix-ci-production-worker-emerald-worker-1.service";
          target = "/secrets";
        };
      };

      # SECURITY: Only the worker authentication key enters the isolated guest.
      extraServiceConfig.LoadCredential = [
        "worker-private-key:${workerKeyPath}"
      ];

      extraCoordinatorServiceConfig.LoadCredential = [
        "worker-private-key:/secrets/worker-private-key"
      ];

      config = {
        name = "emerald-worker-1";
        leader = "https://api.nix-ci.com";
        private-key-file = "/run/credentials/nix-ci-production-coordinator.service/worker-private-key";
      };

      # WHY: Restart the worker if its encrypted Clan var changes without
      # putting the plaintext credential in a derivation.
      extraRestartTriggers = [
        (builtins.hashFile "sha256" ../../vars/per-machine/emerald/nix-ci-worker/worker-private-key/secret)
      ];
    };
  };

  # WHY: earlyoom picks the largest process, which is always this VM; a
  # killed VM restarts every job it held (docs/self-hosted-ci.md#protecting-the-desktop).
  systemd.services."nix-ci-production-worker-emerald-worker-1".serviceConfig.OOMScoreAdjust = -500;

  assertions = [
    {
      assertion = config.services.nix-ci.production.worker.workers."emerald-worker-1".auto-wipe;
      message = "The NixCI safe worker must wipe its VM disk between tenants.";
    }
    {
      assertion = config.services.nix-ci.production.worker.workers."emerald-worker-1".local-network == "10.10.0.0/16";
      message = "The NixCI safe worker must be blocked from the home LAN.";
    }
    {
      assertion = config.services.nix-ci.production.worker.workers."emerald-worker-1".config.private-key-file
        == "/run/credentials/nix-ci-production-coordinator.service/worker-private-key";
      message = "The NixCI worker key must be loaded through a systemd credential.";
    }
    {
      assertion = (config.services.nix-ci.production.worker.workers."emerald-worker-1".config.private-key or null) == null;
      message = "The NixCI worker private key must not be embedded in Nix configuration.";
    }
    {
      assertion = config.systemd.services."nix-ci-production-worker-emerald-worker-1".serviceConfig.LoadCredential
        == [ "worker-private-key:${workerKeyPath}" ];
      message = "The safe worker host service must load only the worker key.";
    }
    {
      assertion = config.services.nix-ci.production.worker.innerSystems."emerald-worker-1".config.systemd.services."nix-ci-production-coordinator".serviceConfig.LoadCredential
        == [ "worker-private-key:/secrets/worker-private-key" ];
      message = "The safe worker coordinator must re-load its key from the guest credential mount.";
    }
    {
      assertion = config.systemd.services."nix-ci-production-worker-emerald-worker-1".serviceConfig.OOMScoreAdjust == -500;
      message = "The NixCI worker VM must keep OOMScoreAdjust = -500 so earlyoom does not pick it first.";
    }
  ];
}
