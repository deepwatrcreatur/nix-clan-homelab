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
  # WHY: consume llm-agents.packages directly (matching herdr.nix) so packages
  # evaluate with llm-agents' own scope (e.g. installAgentSkills) and hit
  # cache.numtide.com. rtk likewise comes from llm-agents (not pkgs.rtk):
  # ./rtk-hooks.nix below receives this same derivation for its activation
  # hooks, so the generated OpenCode plugin (dual v1/v2 since rtk 1.3) always
  # matches the CLI binary, with no bin/rtk collision.
  agentPackages = inputs.llm-agents.packages.${system};
in
{
  imports = [
    (import ./rtk-hooks.nix { rtk = agentPackages.rtk; })
    ./agent-guards.nix
    (import ./roundtable-mcp.nix { inherit inputs; })
    (import ./agent-fleet-ops.nix { inherit inputs; })
  ];

  options.programs.coding-agents.enable = lib.mkEnableOption "AI coding agent packages and integrations" // {
    default = true;
  };

  config = lib.mkIf cfg.enable {
    programs.agent-guards.enable = lib.mkDefault true;
    programs.roundtable-mcp.enable = lib.mkDefault true;
    programs.agent-fleet-ops.enable = lib.mkDefault true;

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
