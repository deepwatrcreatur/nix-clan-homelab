# NixOS rescue images for homelab machines (nch-sny.72, docs/rescue.md).
{ inputs, lib, ... }:
let
  mkRescue =
    system: modules:
    inputs.nixpkgs.lib.nixosSystem {
      modules = [
        ./_nixos/rescue/iso.nix
        { nixpkgs.hostPlatform = system; }
      ]
      ++ modules;
    };
  graphical = [
    ./_nixos/rescue/graphical.nix
    { isoImage.edition = "rescue-graphical"; }
  ];
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      isoTest =
        args:
        pkgs.callPackage ./_nixos/rescue/test.nix (
          {
            nixpkgs = inputs.nixpkgs;
            mkRescue = mkRescue system;
          }
          // args
        );
    in
    lib.mkIf (system == "x86_64-linux") {
      packages.rescue-iso = (mkRescue system [ ]).config.system.build.isoImage;
      packages.rescue-graphical-iso = (mkRescue system graphical).config.system.build.isoImage;

      checks.rescue-iso = isoTest { };
      checks.rescue-graphical-iso = isoTest { edition = graphical; };
    };
}
