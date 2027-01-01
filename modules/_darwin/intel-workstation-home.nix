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
  beadsRust = pkgs.callPackage ../_packages/beads-rust.nix { };
  fnoxLib = import (inputs.fnox + "/lib/default.nix") { inherit lib pkgs; };
  # Set by modules/_nixos/workstation-user-secrets.nix once the Mac is a
  # migrated clan machine; null before that.
  credentialsDirectory = config.home.sessionVariables.WORKSTATION_CREDENTIALS_DIRECTORY or null;
  # WHY: claude comes from Homebrew here; fnox wrappers need a
  # package, so these hand fnox the Homebrew binaries.
  brewBin =
    name:
    pkgs.writeShellScriptBin name ''
      exec /usr/local/bin/${name} "$@"
    '';
in
{
  imports = [
    (import ../_hm/workstation-developer/herdr.nix { inherit (inputs) llm-agents; })
    (import ../_hm/workstation-developer/hunk.nix { hunk = inputs.hunk-darwin; })
    (import ../_hm/workstation-developer/rtk-hooks.nix { inherit (agents) rtk; })
    (import ../_hm/workstation-developer/agent-fleet-ops.nix { inherit inputs; })
    ../_hm/workstation-developer/agent-guards.nix
    ../_hm/workstation-desktop/htpc-switch.nix
    ../_hm/workstation-desktop/plex-htpc.nix
    ../_hm/workstation-desktop/youtube-tv.nix
    ../_hm/workstation-developer/cass-session-search.nix
    ../_hm/workstation-desktop/rclone-scripts.nix
    inputs.fnox.homeManagerModules.default
    # WHY: same GitHub key use as phoenix and emerald: the Mac's
    # ~/.ssh/id_ed25519 signs commits and carries git push/pull, so it must be
    # registered on GitHub as both a signing and an authentication key.
    ../_hm/emerald-shell/git-ssh-signing.nix
    ../_hm/emerald-shell/ssh-agent.nix
  ];

  programs.git.settings = {
    user.name = "Anwer Khan";
    user.email = "deepwatrcreatur@gmail.com";
    url."ssh://git@github.com/".insteadOf = "https://github.com/";
    # GOTCHA: as on phoenix, keep Homebrew's own GitHub fetches on HTTPS
    # (the longest matching insteadOf wins).
    url."https://github.com/Homebrew/".insteadOf = "https://github.com/Homebrew/";
  };

  # WHY: same seeding as the Linux workstations
  # (../_hm/workstation-developer/fnox.nix): clan vars restore the store's
  # values; a Mac outside the vars starts empty (`fnox set` by hand).
  programs.fnox = {
    enable = true;
    package = inputs.fnox.packages.${system}.default;
    recipients = [ ];
    # WHY: the operator may have a writable fnox config with other credentials.
    configRelativePath = lib.mkIf (credentialsDirectory != null) "fnox/clan-defaults.toml";
    seedSecretSources = lib.optionalAttrs (credentialsDirectory != null) (
      lib.mapAttrs (_: file: [ "${credentialsDirectory}/${file}" ]) (
        import ../_hm/workstation-developer/fnox-seed-files.nix
      )
    );
    sshIdentity.enable = true;
    gitCredentialHelper.enable = true;
    # WHY: fnox's defaults wrap nixpkgs 26.05 builds, months behind; build
    # the same defaults around the current tools instead.
    # GOTCHA: fnox's own gh-fnox installs no `gh`, so non-interactive shells
    # (ssh, Heeler) had none; the repo's gh-fnox below also links bin/gh, as on
    # the Linux workstations. Both ship bin/gh-fnox, so drop fnox's copy.
    wrappedCommands = builtins.removeAttrs (fnoxLib.defaultWrappedCommandSpecs {
      pkgs = pkgs // {
        claude-code = brewBin "claude";
        gemini-cli = agents.gemini-cli;
        opencode = intelBinaries.opencode;
      };
    }) [ "gh-fnox" ];
  };

  programs.herdr = {
    enable = true;
    # WHY: herdr's own flake builds x86_64-darwin from source and is the
    # Intel build known to work; llm-agents' overlay copy is untested here.
    package = inputs.herdr.packages.${system}.default;
    desktopApp = {
      enable = true;
      package = agents.herdr-app;
    };
    core.package = agents.herdr-core;
  };
  programs.hunk-custom.enable = true;
  programs.cass-session-search.enable = true;
  programs.rclone-scripts.enable = true;
  programs.agent-guards.enable = true;
  programs.agent-fleet-ops.enable = true;
  # WHY: every Intel Mac is a candidate TV box (docs/htpc.md).
  programs.youtube-tv.enable = true;
  programs.plex-htpc.enable = true;
  programs.htpc-switch.enable = true;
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

  # WHY: qmd's flake has no x86_64-darwin node_modules hash, so it comes from
  # npm, pinned here. The npm prefix matches user-workstation-developer.
  home.file.".npmrc".text = ''
    prefix=${config.home.homeDirectory}/.npm-global
    cache=${config.home.homeDirectory}/.npm-cache
  '';
  home.sessionPath = [ "${config.home.homeDirectory}/.npm-global/bin" ];
  home.activation.npmGlobalPackages = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # GOTCHA: a subshell keeps this PATH from leaking into later steps.
    (
    export PATH=${lib.makeBinPath [ pkgs.nodejs pkgs.coreutils ]}:/usr/bin:/bin
    prefix="$HOME/.npm-global"
    for spec in @tobilu/qmd@2.9.0; do
      name="''${spec%@*}"
      want="''${spec##*@}"
      have=$(node -p "require('$prefix/lib/node_modules/$name/package.json').version" 2>/dev/null || true)
      if [ "$have" != "$want" ]; then
        # GOTCHA: needs network; a failed install warns instead of failing
        # the whole activation.
        run npm install --global --prefix "$prefix" "$spec" \
          || echo "warning: npm install of $spec failed; rerun darwin-rebuild switch" >&2
      fi
    done
    )
  '';

  home.packages =
    # 0. gh-fnox, which also provides `gh` (see programs.fnox above).
    [ (pkgs.callPackage ../_packages/gh-fnox.nix { fnox = config.programs.fnox.package; }) ]
    # 1. llm-agents, built from source for this system.
    # (rtk comes from rtk-hooks; bw-fnox from programs.fnox.)
    ++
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
      antigravity-cli
      flow-control
      forgecode
      kilocode-cli
      opencode
      workmux
    ])
    # 4. nixpkgs 26.05.
    ++ (with pkgs; [
      # WHY: pi's llm-agents build rejects x86_64-darwin; this is older.
      pi-coding-agent
      ansible
      bandwhich
      beads
      bitwarden-cli
      bun
      cargo
      cargo-binstall
      cloc
      cmake
      doxx
      dysk
      ffmpeg
      ffmpegthumbnailer
      git-lfs
      glances
      gnupg
      grex
      hyperfine
      jnv
      lazygit
      lsof
      mediainfo
      meld
      mergiraf
      miller
      mix2nix
      mosh
      navi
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
      # (spinnyfetch is left out: its Go code reads Linux-only syscall structs.)
    ])
    ++ [
      inputs.nix-deepseek-harness.packages.${system}.default
      inputs.nix-cmux-tui.packages.${system}.default
      inputs.leaf.packages.${system}.default
      inputs.nix-markit.packages.${system}.default
      # The repo's work queue (AGENTS.md); same wrapper as the Linux homes.
      beadsRust
      (pkgs.callPackage ../_packages/beads-queue.nix {
        beads-rust = beadsRust;
        script = ../../scripts/beads-queue.sh;
      })
    ];
}
