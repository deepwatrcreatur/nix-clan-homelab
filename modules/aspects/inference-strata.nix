# WHY: GPU-accelerated inference with Strata (Qwen3.8-Flash-Next 125B) on Tesla P40 (docs/emerald-migration.md#part-2).
{ inputs, ... }:
{
  den.aspects.inference-strata.nixos =
    { lib, pkgs, ... }:
    {
      imports = [ inputs.nix-strata.nixosModules.default ];

      services.strata-inference = {
        enable = true;
        package = inputs.nix-strata.packages.${pkgs.stdenv.hostPlatform.system}.strata-inference-p40;
        host = "0.0.0.0";
        port = 8000;
        modelsDir = "/var/lib/strata/models";
        openFirewall = true;
      };

      networking.firewall.allowedTCPPorts = [ 8000 ];
      boot.kernel.sysctl."vm.overcommit_memory" = lib.mkDefault 1;
    };
}
