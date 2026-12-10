# WHY: GUI apps with no usable Nix build on macOS come from Homebrew casks;
# nix-homebrew installs Homebrew itself so a fresh Mac needs no manual step.
# The cask list is macminim4's from unified (hosts/macminim4/homebrew.nix,
# modules/nix-darwin/homebrew.nix and its common/ modules) plus browsers:
# Nixpkgs drops x86_64-darwin after 26.05, while the casks keep updating.
{ nix-homebrew }:
{ config, lib, pkgs, ... }:
let
  isIntel = pkgs.stdenv.hostPlatform.isx86_64;
in
{
  imports = [ nix-homebrew.darwinModules.nix-homebrew ];

  nix-homebrew = {
    enable = true;
    user = config.system.primaryUser;
    # WHY: taps are plain strings in homebrew.taps, so brew must manage them.
    mutableTaps = true;
  };

  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = false;
      # GOTCHA: anything installed with `brew` by hand and not listed here
      # is uninstalled on the next switch.
      cleanup = "uninstall";
    };
    taps = [
      "manaflow-ai/cmux"
      "xykong/tap"
    ];
    casks = [
      "applite"
      "cmux"
      "coteditor"
      "discord"
      "firefox"
      "flux-markdown"
      "font-fira-code"
      "ghostty"
      "gitkraken"
      "google-chrome"
      "hammerspoon"
      "karabiner-elements"
      "krita"
      "maccy"
      "rustdesk"
      "telegram"
      "visual-studio-code"
      "vlc"
      "zen"
      "zoom"
    ]
    # WHY: the raycast cask requires arm64 since Raycast dropped Intel Macs.
    ++ lib.optionals (!isIntel) [ "raycast" ];
  };
}
