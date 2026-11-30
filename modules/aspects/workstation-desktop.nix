{ den, inputs, ... }:
{
  den.aspects.workstation-desktop = {
    includes = [
      den.aspects.nixos-base
      den.aspects.linuxbrew
    ];
    nixos = import ../_nixos/workstation.nix { inherit inputs; };
  };
}
