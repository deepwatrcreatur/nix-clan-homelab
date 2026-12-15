# User-side server persona aspect.
# Ported from unified users/deepwatrcreatur/aspects/server.nix and den/aspects/user-server.nix.
{ den, ... }:
{
  den.aspects.user-server = {
    nixos =
      { ... }:
      {
        # WHY: bash login shell preserves non-interactive SSH tooling; interactive sessions drop into fish
        custom.fishInteractiveShell.users = [ "deepwatrcreatur" ];
      };

    homeManager =
      { pkgs, ... }:
      {
        programs.bash.enable = true;
        programs.fish.enable = true;

        home.packages = with pkgs; [
          htop
        ];
      };
  };
}
