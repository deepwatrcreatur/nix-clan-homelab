# NixOS rescue images for homelab machines (nch-sny.72, docs/rescue.md).
{ inputs, lib, ... }:
let
  mkRescue =
    system: modules:
    inputs.nixpkgs.lib.nixosSystem {
      modules = [
        ./_nixos/rescue
        { nixpkgs.hostPlatform = system; }
      ]
      ++ modules;
    };
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      packages.rescue-iso = (mkRescue system [ ]).config.system.build.isoImage;

      checks.rescue-iso = pkgs.callPackage ./_nixos/rescue/test.nix {
        nixpkgs = inputs.nixpkgs;
        mkRescue = mkRescue system;
      };
    };
}
