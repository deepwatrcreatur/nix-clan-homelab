{ inputs }:
# modules/home-manager/common/coding-agents.nix
# AI coding agents configuration
# Uses llm-agents.nix for packages and ./rtk-hooks.nix for RTK hooks
# (inlined from the retired nix-rtk flake; llm-agents ships no HM module)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.coding-agents;
  system = pkgs.stdenv.hostPlatform.system;
  # WHY: agentPackages.rtk is passed to ./rtk-hooks.nix below, so the CLI
  # and the activation hooks run the same derivation; a second rtk (e.g.
  # pkgs.rtk) would collide on bin/rtk in the home-manager path.
  # GOTCHA: the newest llm-agents packages need newer-nixpkgs pieces
  # (`installAgentSkills` for workmux, `rust_1_100` for ccusage, an
  # aws-lc that aws-lc-sys accepts for goose/codex) that exist in
  # llm-agents' nixpkgs pin but not yet in clan's 26.05 pin, so borrow
  # those derivations until clan nixpkgs catches up (the optionalAttrs
  # guards drop each shim then). Add names here when a future
  # llm-agents bump makes eval/build name a new missing piece.
  llmPkgs = inputs.llm-agents.inputs.nixpkgs.legacyPackages.${system};
  pkgsExt = pkgs.extend (
    _final: _prev:
    lib.optionalAttrs (!(pkgs ? installAgentSkills)) {
      installAgentSkills = llmPkgs.installAgentSkills;
    }
    // lib.optionalAttrs (!(pkgs ? rust_1_100)) {
      rust_1_100 = llmPkgs.rust_1_100;
    }
    // lib.optionalAttrs (lib.versionOlder pkgs.aws-lc.version llmPkgs.aws-lc.version) {
      aws-lc = llmPkgs.aws-lc;
    }
  );
  agentPackages = (pkgsExt.extend inputs.llm-agents.overlays.shared-nixpkgs).llm-agents;
  # WHY: codex uses `VecDeque::retain_back` (Rust 1.100+), so rebuild
  # just codex with llm-nixpkgs' rust_1_100 rustPlatform; a pkgs-wide
  # rustPlatform override would also rebuild ripgrep with 1.100, whose
  # tests fail there. Drop when clan rustc reaches 1.100. The lexical
  # binding shadows `codex` in the `with agentPackages` list below.
  codex =
    if lib.versionOlder pkgs.rustc.version "1.100" then
      pkgsExt.callPackage (inputs.llm-agents.outPath + "/packages/codex/package.nix") {
        rustPlatform = llmPkgs.rust_1_100.packages.stable.rustPlatform;
        buildRustPackageCached =
          pkgsExt.callPackage (inputs.llm-agents.outPath + "/lib/build-rust-package-cached.nix") {
            rustPlatform = llmPkgs.rust_1_100.packages.stable.rustPlatform;
          };
        cargoDefaultProfileHook = agentPackages.cargoDefaultProfileHook;
        mkUpdater = import (inputs.llm-agents.outPath + "/lib/mk-updater.nix") { inherit lib; };
      }
    else
      agentPackages.codex;
in
{
  imports = [
    (import ./rtk-hooks.nix { rtk = agentPackages.rtk; })
    ./agent-guards.nix
  ];

  options.programs.coding-agents.enable = lib.mkEnableOption "AI coding agent packages and integrations" // {
    default = true;
  };

  config = lib.mkIf cfg.enable {
    programs.agent-guards.enable = lib.mkDefault true;

    # Enable RTK hooks with Claude enabled by default
    programs.rtk-hooks = {
      enable = lib.mkDefault true;
      integrations = {
        claude.enable = true;
        codex.enable = true;
        gemini.enable = true;
        opencode.enable = true;
      };
    };

    home.file.".claude/.keep".text = "";

    # rtkHooks writes RTK.md into ~/.claude and runs before home.file links are
    # created, so .keep alone cannot create it on a host's first activation.
    home.activation.ensureClaudeDir = lib.hm.dag.entryBetween [ "rtkHooks" ] [ "writeBoundary" ] ''
      run mkdir -p "$HOME/.claude"
    '';

    # Install coding agent packages from llm-agents overlay.
    home.packages =
      with agentPackages;
      [
        # Core agents
        rtk
        claude-code
        # WHY: since the llm-agents pin bump, its `opencode` package tracks
        # the OpenCode 2 release line (2.4.5) and still installs
        # bin/opencode upstream, so no rename wrapper is needed; the
        # separate `opencode2` package is the same 2.4.5 via npm.
        opencode
        codex
        gemini-cli
        amp
        copilot-cli
        cursor-agent
        forgecode
        goose-cli
        kilocode-cli
        pi
        crush
        agent-deck
        workmux
        inputs.nix-deepseek-harness.packages.${system}.default

        # Utilities
        ccstatusline
      ]
      ++ lib.optionals (agentPackages ? ccusage) [ ccusage ]
      ++ lib.optionals (agentPackages ? antigravity-cli) [ antigravity-cli ]
      ++ lib.optionals (agentPackages ? ccusage-amp) [ ccusage-amp ]
      ++ lib.optionals (agentPackages ? ccusage-codex) [ ccusage-codex ]
      ++ lib.optionals (agentPackages ? ccusage-opencode) [ ccusage-opencode ]
      # WHY: Codex's Linux sandbox expects bwrap on PATH; without it Codex warns
      # and falls back to its bundled copy.
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.bubblewrap ];
  };
}
