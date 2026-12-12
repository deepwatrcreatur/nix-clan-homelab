# WHY: GUI apps with no usable Nix build on macOS come from Homebrew casks;
# nix-homebrew installs Homebrew itself so a fresh Mac needs no manual step.
# The cask list is macminim4's from unified (hosts/macminim4/homebrew.nix,
# modules/nix-darwin/homebrew.nix and its common/ modules) plus browsers,
# GUI apps and coding agents that moved here from Nix: Nixpkgs drops
# x86_64-darwin after 26.05 and llm-agents never had it, while these casks
# keep shipping current Intel builds.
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
    # WHY: homebrew.taps installs the taps, so brew must be able to change them.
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
    # GOTCHA: Homebrew 6 refuses formulae and casks from untrusted taps
    # (HOMEBREW_REQUIRE_TAP_TRUST); without `trusted` the first switch failed
    # on opencode-v2 and flux-markdown.
    taps = map (name: { inherit name; trusted = true; }) [
      "anomalyco/tap"
      "manaflow-ai/cmux"
      "xykong/tap"
    ];
    # GOTCHA: Homebrew no longer builds Intel bottles, so formulae compile
    # from source here (and pull go/rust as source builds too). Only
    # formulae with an `all` bottle, a prebuilt Intel download, or no Nix
    # equivalent belong in this list; macminim4's cmake, fish, doxx and bd
    # come from Nix on Intel instead, and mactop is Apple Silicon only.
    # bitwarden-cli comes from Nix: its Intel source build pulls LLVM, Rust,
    # Node and Python, and broke in Homebrew's python@3.15 formula.
    brews = [
      "ccat"
      "mole"
      # WHY: prebuilt darwin-x64 binary at the current 2.x line; the core
      # opencode formula builds from source with bun, rust and zig.
      "anomalyco/tap/opencode-v2"
    ];
    casks = [
      "applite"
      "bitwarden"
      "claude-code"
      "cmux"
      "codex"
      "copilot-cli"
      "coteditor"
      "cursor-cli"
      "cyberduck"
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
      "obsidian"
      "rustdesk"
      "telegram"
      "visual-studio-code"
      "vlc"
      "wezterm"
      "zen"
      "zoom"
    ]
    # WHY: the raycast cask requires arm64 since Raycast dropped Intel Macs.
    ++ lib.optionals (!isIntel) [ "raycast" ];
  };
}
