{
  description = "Private NixCI safe worker extension for Emerald";

  inputs = {
    homelab.url = "path:..";

    # WHY: Private NorfairKing/nix-ci repo stays isolated to this nested flake
    # so public CI checks on the root flake do not require SSH access to it.
    nix-ci = {
      url = "git+ssh://git@github.com/NorfairKing/nix-ci?rev=6bcbe5a5bdc7b8afc16ef486f107330cae0b5fad";
      inputs.nixpkgs.follows = "homelab/nixpkgs";
    };
  };

  outputs =
    { homelab, nix-ci, ... }:
    {
      nixosConfigurations.emerald = homelab.lib.withNixCiWorker nix-ci;
    };
}
