# WHY: Declarative NixOS service runtime via OpenTofu providers for homeserver (nch-sny.16).
{ inputs, ... }:
{
  den.aspects.declarative-runtime.nixos =
    { pkgs, ... }:
    {
      imports = [
        inputs.declarative-runtime.nixosModules.default
      ];

      # WHY: declarative-runtime pins the keycloak provider schema to 5.9.0; align the host provider package.
      nixpkgs.overlays = [
        (_final: prev: {
          terraform-providers = prev.terraform-providers // {
            keycloak_keycloak =
              inputs.declarative-runtime.inputs.nixpkgs.legacyPackages.${prev.stdenv.hostPlatform.system}.terraform-providers.keycloak_keycloak;
          };
        })
      ];

      environment.systemPackages = [ pkgs.opentofu ];
    };
}
