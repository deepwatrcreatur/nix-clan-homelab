{ den, inputs, ... }:
{
  den.aspects.workstation-desktop = {
    includes = [
      den.aspects.nixos-base
      den.aspects.linuxbrew
      den.aspects.desktop-disks
    ];
    nixos = import ../_nixos/workstation.nix { inherit inputs; };
  };
}
