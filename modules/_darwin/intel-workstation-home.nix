# WHY: macminim4's developer home (unified) for an Intel Mac. llm-agents has
# no x86_64-darwin packages, so each tool comes from the first source that
# still ships current Intel builds:
#   1. llm-agents built against this nixpkgs (overlays.shared-nixpkgs): tools
#      it builds from source.
#   2. ./intel-agent-binaries.nix: upstream Intel binaries llm-agents skips.
#   3. Homebrew casks/formulae (../_darwin/homebrew.nix).
#   4. nixpkgs 26.05, the last release with x86_64-darwin.
{ inputs }:
{ config, lib, pkgs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
  agents = pkgs.llm-agents;
  intelBinaries = pkgs.callPackage ./intel-agent-binaries.nix { };
  fnoxLib = import (inputs.fnox + "/lib/default.nix") { inherit lib pkgs; };
  # WHY: claude and opencode come from Homebrew here; fnox wrappers need a
  # package, so these hand fnox the Homebrew binaries.
  brewBin =
    name:
    pkgs.writeShellScriptBin name ''
      exec /usr/local/bin/${name} "$@"
    '';
in
{
  imports = [
    (import ../_hm/workstation-developer/herdr.nix { inherit (inputs) herdr llm-agents-herdr-app; })
    (import ../_hm/workstation-developer/hunk.nix { hunk = inputs.hunk-darwin; })
    (import ../_hm/workstation-developer/rtk-hooks.nix { inherit (agents) rtk; })
    ../_hm/workstation-developer/agent-guards.nix
    ../_hm/workstation-developer/cass-session-search.nix
    ../_hm/workstation-desktop/rclone-scripts.nix
    inputs.fnox.homeManagerModules.default
  ];

  # GOTCHA: pyrite is not a clan machine, so no clan vars reach it. fnox
  # starts empty; store GITHUB_TOKEN and other keys with `fnox set`.
  programs.fnox = {
    enable = true;
    package = inputs.fnox.packages.${system}.default;
    recipients = [ ];
    sshIdentity.enable = true;
    gitCredentialHelper.enable = true;
    # WHY: fnox's defaults wrap nixpkgs 26.05 builds, months behind; build
    # the same defaults around the current tools instead.
    wrappedCommands = fnoxLib.defaultWrappedCommandSpecs {
      pkgs = pkgs // {
        claude-code = brewBin "claude";
        gemini-cli = agents.gemini-cli;
        opencode = brewBin "opencode";
      };
    };
  };

  programs.herdr.enable = true;
  programs.hunk-custom.enable = true;
  programs.cass-session-search.enable = true;
  programs.rclone-scripts.enable = true;
  programs.agent-guards.enable = true;
  programs.rtk-hooks = {
    enable = true;
    integrations = {
      claude.enable = true;
      codex.enable = true;
      gemini.enable = true;
      opencode.enable = true;
    };
  };

  # Matches coding-agents.nix: rtkHooks writes into ~/.claude before
  # home.file links exist on a first activation.
  home.file.".claude/.keep".text = "";
  home.activation.ensureClaudeDir = lib.hm.dag.entryBetween [ "rtkHooks" ] [ "writeBoundary" ] ''
    run mkdir -p "$HOME/.claude"
  '';

  home.packages =
    # 1. llm-agents, built from source for this system.
    # (rtk comes from rtk-hooks; gh-fnox and bw-fnox from programs.fnox.)
    (with agents; [
      gemini-cli
      crush
      agent-deck
      ccstatusline
      ccusage
    ])
    # 2. Upstream Intel binaries.
    ++ (with intelBinaries; [
      amp
      forgecode
      kilocode-cli
      workmux
    ])
    # 4. nixpkgs 26.05.
    ++ (with pkgs; [
      # WHY: pi's llm-agents build rejects x86_64-darwin; this is older.
      pi-coding-agent
      ansible
      bandwhich
      beads
      bun
      cargo
      cargo-binstall
      cloc
      cmake
      doxx
      dysk
      ffmpeg
      ffmpegthumbnailer
      flow-control
      git-lfs
      glances
      gnupg
      grex
      hyperfine
      jnv
      lazygit
      lsof
      mediainfo
      megacmd
      meld
      mergiraf
      miller
      mix2nix
      mosh
      navi
      neohtop
      nh
      nodejs
      obsidian-export
      poppler-utils
      procs
      pstree
      rage
      rbw
      rename
      sad
      sops
      ssh-to-age
      tailspin
      unar
      watch
      xdg-ninja
      yazi
      yt-dlp
      (callPackage ../_hm/emerald-shell/spinnyfetch.nix { })
    ])
    ++ [
      inputs.nix-deepseek-harness.packages.${system}.default
      inputs.nix-cmux-tui.packages.${system}.default
      inputs.leaf.packages.${system}.default
      inputs.nix-markit.packages.${system}.default
    ];
}
