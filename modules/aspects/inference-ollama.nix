# WHY: GPU-accelerated inference with Ollama and Tesla P40 support (docs/emerald-migration.md#part-2).
{ inputs, ... }:
{
  den.aspects.inference-ollama.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.tesla-inference-flake.nixosModules.default ];

      nixpkgs.overlays = [
        inputs.tesla-inference-flake.overlays.ollama-official-binaries
        inputs.tesla-inference-flake.overlays.llama-cpp-tesla
        inputs.tesla-inference-flake.overlays.gpu-tools
      ];

      nixpkgs.config.allowUnsupportedSystem = true;
      nixpkgs.config.cudaForwardCompat = false;

      tesla-inference = {
        enable = true;
        gpu = "P40";
        monitoring.enable = true;
        optimizations.enableKernelParams = false;
        ollama = {
          enable = true;
          package = pkgs.ollama-official-binaries;
          host = "0.0.0.0";
          port = 11434;
          modelsPath = "/var/lib/ollama";
          environmentVariables = {
            CUDA_VISIBLE_DEVICES = "0";
            OLLAMA_GPU_OVERHEAD = "0";
            LD_LIBRARY_PATH = "/run/opengl-driver/lib";
          };
        };
      };

      # Tesla P40 (Pascal architecture) is supported via NVIDIA 580.xx Legacy drivers
      hardware.nvidia.package = lib.mkForce config.boot.kernelPackages.nvidiaPackages.legacy_580;
      hardware.nvidia.powerManagement.enable = lib.mkDefault false;

      users.users.ollama = {
        isSystemUser = true;
        group = "ollama";
        home = "/var/lib/ollama";
      };
      users.groups.ollama = { };

      systemd.tmpfiles.rules = [
        "Z ${config.tesla-inference.ollama.modelsPath} 0770 ollama ollama -"
      ];

      boot.kernel.sysctl."vm.overcommit_memory" = 1;
      networking.firewall.allowedTCPPorts = [ 11434 ];
    };
}
