# WHY: pyrite is Intel; an arm64-only cask fails `brew bundle` during
# darwin-rebuild switch, and the macminim4 casks and macOS defaults must
# stay declared.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      darwin = config.flake.darwinConfigurations.pyrite.config;
      casks = map (c: c.name) darwin.homebrew.casks;
      expected = [ "cmux" "ghostty" "karabiner-elements" "visual-studio-code" "zoom" ];
    in
    {
      checks.pyrite-darwin =
        assert darwin.homebrew.enable && darwin.nix-homebrew.enable;
        assert lib.all (c: lib.elem c casks) expected;
        assert !(lib.elem "raycast" casks);
        assert darwin.system.defaults.dock.orientation == "left";
        assert darwin.system.defaults.finder.ShowPathbar;
        assert darwin.system.defaults.NSGlobalDomain.KeyRepeat == 2;
        assert lib.hasInfix "AutomaticallyInstallMacOSUpdates -bool false"
          darwin.system.activationScripts.postActivation.text;
        pkgs.runCommand "pyrite-darwin" { } "touch $out";
    };
}
