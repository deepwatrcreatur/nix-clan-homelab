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
    # on flux-markdown.
    taps = map (name: { inherit name; trusted = true; }) [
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
    ];
    casks = [
      "applite"
      # WHY: manages HiDPI scaling and HDMI display-disconnect protection
      # (prevents the BenQ blanking loop when the Sony OLED TV sleeps).
      "betterdisplay"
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
      # WHY: Hex has no Intel Mac build; Handy provides local dictation via an Intel cask.
      "handy"
      # WHY: mpv-based media player; the cask stays current on Intel, while
      # nixpkgs' iina lags and loses x86_64-darwin after 26.05.
      "iina"
      "karabiner-elements"
      "krita"
      "maccy"
      # WHY: megacmd and neohtop moved from nixpkgs, whose 26.05 builds lag
      # (2.5.2, 1.2.0) and lose x86_64-darwin; the casks ship current Intel builds.
      "megacmd-app"
      "neohtop"
      "obsidian"
      "rustdesk"
      "telegram"
      "visual-studio-code"
      "vivaldi"
      "vlc"
      "wezterm"
      "zen"
      "zoom"
    ]
    # WHY: the raycast cask requires arm64 since Raycast dropped Intel Macs.
    ++ lib.optionals (!isIntel) [ "raycast" ]
    # WHY: programs.plex-htpc lives in Home Manager, which cannot install
    # casks (modules/_hm/workstation-desktop/plex-htpc.nix).
    ++ lib.optional
      (config.home-manager.users.${config.system.primaryUser}.programs.plex-htpc.enable or false)
      "plex-htpc";
  };
}
