# What a workstation's terminal adds to user-operator: language tooling, the
# Clan checkout's Just recipes and development packages.
{ den, inputs, ... }:
{
  den.aspects.user-workstation-shell = {
    includes = [ den.aspects.user-operator ];
    homeManager =
      { pkgs, ... }:
      {
        imports = [
          ../_hm/emerald-shell/helix/language-tools.nix
          ../_hm/emerald-shell/just.nix
          (import ../_hm/emerald-shell/workstation-packages.nix { inherit inputs; })
        ];

        home.packages = [ pkgs.meld ];
        programs.git.settings = {
          diff.guitool = "meld";
          merge.guitool = "meld";
        };
      };
  };
}
