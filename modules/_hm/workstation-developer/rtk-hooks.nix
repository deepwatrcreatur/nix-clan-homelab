# RTK hook integration for AI coding agents.
# Manages installation/uninstallation of RTK hooks for supported CLI tools.
#
# WHY: inlined from github:deepwatrcreatur/nix-rtk (now retired).
# llm-agents.nix provides the rtk package but no home-manager module, and
# the module logic is a single small file, so it lives here rather than
# in a separate flake that every consumer must pin and follow.
{ rtk }:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.rtk-hooks;

  # RTK integration flags for each supported agent
  integrations = {
    claude = {
      description = "Claude Code";
      flags = [
        "--global"
        "--auto-patch"
      ];
    };
    codex = {
      description = "OpenAI Codex";
      flags = [
        "--global"
        "--codex"
      ];
    };
    gemini = {
      description = "Google Gemini CLI";
      flags = [
        "--global"
        "--gemini"
        "--auto-patch"
      ];
    };
    opencode = {
      description = "OpenCode";
      flags = [
        "--global"
        "--opencode"
      ];
    };
  };

  enabledIntegrations = lib.filterAttrs (_: v: v.enable) cfg.integrations;
  enabledNames = lib.attrNames enabledIntegrations;

  # State tracking for idempotent hook management
  # WHY: version 2 forces a one-time reinstall on machines whose state
  # file says version 1, so `rtk init` regenerates hook files (notably
  # the OpenCode plugin, dual v1/v2 since rtk 1.3 in llm-agents) with
  # the rtk binary this module now receives.
  desiredState = builtins.toJSON {
    version = 2;
    enabled = enabledNames;
  };

  shellArgs = args: lib.concatStringsSep " " (map lib.escapeShellArg args);
in
{
  options.programs.rtk-hooks = {
    enable = lib.mkEnableOption "RTK hook management for AI coding agents";

    integrations = lib.mapAttrs (name: meta: {
      enable = lib.mkEnableOption "RTK hook for ${meta.description}";
    }) integrations;
  };

  config = lib.mkIf cfg.enable {
    # Ensure RTK is available.
    # INVARIANT: callers pass the same rtk derivation they put on the CLI
    # (agentPackages.rtk); two different rtk derivations in
    # home.packages collide on bin/rtk in the home-manager path.
    home.packages = [ rtk ];

    # Manage hook installation/uninstallation
    home.activation.rtkHooks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      state_dir="${config.xdg.stateHome}/rtk-hooks"
      state_file="$state_dir/state.json"
      desired_state=${lib.escapeShellArg desiredState}
      previous_state=""

      if [ -f "$state_file" ]; then
        previous_state="$(cat "$state_file")"
      fi

      if [ "$previous_state" != "$desired_state" ]; then
        mkdir -p "$state_dir" "$HOME/.claude" "$HOME/.gemini" "$HOME/.config/opencode"

        # Uninstall hooks that were previously enabled
        ${lib.concatMapStringsSep "\n" (name: ''
          case "$previous_state" in
            *'"${name}"'*)
              ${lib.getExe rtk} init ${shellArgs (integrations.${name}.flags ++ [ "--uninstall" ])} 2>/dev/null || true
              ;;
          esac
        '') (lib.attrNames integrations)}

        # Install currently enabled hooks
        ${lib.concatMapStringsSep "\n" (name: ''
          ${lib.getExe rtk} init ${shellArgs integrations.${name}.flags} || true
        '') enabledNames}

        printf '%s' "$desired_state" > "$state_file"
      fi
    '';
  };
}
