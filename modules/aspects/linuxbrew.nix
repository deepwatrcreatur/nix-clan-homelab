{ den, inputs, ... }:
{
  den.aspects.linuxbrew = {
    nixos = { ... }: {
      imports = [ inputs.nix-linuxbrew.nixosModules.default ];
    };
    provides.deepwatrcreatur.homeManager.imports = [
      (import ../_hm/linuxbrew.nix { inherit inputs; })
    ];
  };
}
