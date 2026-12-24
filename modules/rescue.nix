# NixOS rescue images for homelab machines (nch-sny.72, docs/rescue.md).
{ inputs, lib, ... }:
let
  mkSystem =
    system: modules:
    inputs.nixpkgs.lib.nixosSystem {
      modules = [ { nixpkgs.hostPlatform = system; } ] ++ modules;
    };
  editions = {
    rescue = [ ];
    rescue-graphical = [ ./_nixos/rescue/graphical.nix ];
  };
  mkIso =
    system: name: modules:
    mkSystem system (
      [
        ./_nixos/rescue/iso.nix
        { isoImage.edition = name; }
      ]
      ++ editions.${name}
      ++ modules
    );
  mkNetboot =
    system: name: modules:
    mkSystem system (
      [
        ./_nixos/rescue/netboot.nix
        { environment.etc.rescue-edition.text = name; }
      ]
      ++ editions.${name}
      ++ modules
    );
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      iso = mkIso system;
      mkRelease =
        { modules, isoModules, netbootModules }:
        pkgs.callPackage ./_nixos/rescue/release.nix {
          editions = lib.mapAttrs (name: _: {
            iso = (iso name (modules ++ isoModules)).config;
            netboot = (mkNetboot system name (modules ++ netbootModules)).config;
          }) editions;
        };
      isoTest =
        name:
        pkgs.callPackage ./_nixos/rescue/test.nix {
          inherit (inputs) nixpkgs;
          mkRescue = iso name;
          graphical = name == "rescue-graphical";
        };
    in
    lib.mkIf (system == "x86_64-linux") {
      packages = {
        rescue-iso = (iso "rescue" [ ]).config.system.build.isoImage;
        rescue-graphical-iso = (iso "rescue-graphical" [ ]).config.system.build.isoImage;
        # What `rescue-pxe install` publishes on the router.
        rescue-release = mkRelease {
          modules = [ ];
          isoModules = [ ];
          netbootModules = [ ];
        };
      };

      checks = {
        rescue-iso = isoTest "rescue";
        rescue-graphical-iso = isoTest "rescue-graphical";
        rescue-pxe = pkgs.callPackage ./_nixos/rescue/pxe-test.nix {
          inherit (inputs) nixpkgs;
          inherit mkRelease;
        };
      };
    };
}
