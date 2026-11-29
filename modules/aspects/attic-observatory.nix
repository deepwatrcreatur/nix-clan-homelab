# WHY: Attic Observatory web UI for monitoring the binary cache on port 8082 (docs/emerald-migration.md#part-2).
{ inputs, ... }:
{
  den.aspects.attic-observatory.nixos = { ... }: {
    imports = [ inputs.nix-attic-infra.nixosModules.attic-observatory ];

    services.attic-observatory = {
      enable = true;
      theme = "x-dark";
      openFirewall = true;

      nginx = {
        enable = true;
        port = 8082;
      };
    };
  };
}
