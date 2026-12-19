{ llm-agents }:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.herdr;
  system = pkgs.stdenv.hostPlatform.system;
  agentPackages = llm-agents.packages.${system};

  herdrPreflight = pkgs.writeShellScriptBin "herdr-preflight" ''
    set -euo pipefail

    target="''${1:-.}"

    if ! git_root="$(${pkgs.git}/bin/git -C "$target" rev-parse --show-toplevel 2>/dev/null)"; then
      if [ "$(${pkgs.git}/bin/git -C "$target" rev-parse --is-bare-repository 2>/dev/null)" = "true" ]; then
        echo "❌ herdr-preflight: BLOCKED. Current directory is a BARE repository."
        echo "Agents must not mutate files directly in bare checkouts."
        echo "Create a linked worktree instead:"
        echo "  git -C \"$target\" worktree add ${config.projectLayout.worktreesDir}/<repo>/<branch> -b <branch>"
        exit 1
      fi
      echo "ℹ️  herdr-preflight: not inside a git repository."
      exit 0
    fi

    if [ -f "$git_root/.git" ]; then
      echo "✅ herdr-preflight: ALLOWED (linked git worktree detected at $git_root)."
      if command -v btrfs >/dev/null 2>&1 && btrfs subvolume show "$git_root" >/dev/null 2>&1; then
        echo "   [btrfs subvolume detected: isolated from parent snapper snapshots]"
      fi
      exit 0
    elif [ -d "$git_root/.git" ]; then
      echo "⚠️  herdr-preflight: WARNING: Primary repository checkout detected at $git_root."
      echo "To avoid colliding with other agents or operator work, consider creating a linked worktree:"
      echo "  git -C \"$git_root\" worktree add ${config.projectLayout.worktreesDir}/<repo>/<branch> -b <branch>"
      exit 0
    fi
  '';
in
{
  imports = [ ../emerald-shell/project-layout.nix ];

  options.programs.herdr = {
    enable = lib.mkEnableOption "herdr - a terminal-native agent multiplexer";
    desktopApp.enable = lib.mkEnableOption "the herdr desktop app (herdr-app)";
    # WHY: llm-agents' flake has no x86_64-darwin outputs; the Intel Macs pass
    # their own builds instead (intel-workstation-home.nix). Elsewhere these
    # come prebuilt from cache.numtide.com.
    package = lib.mkOption {
      type = lib.types.package;
      default = agentPackages.herdr;
      defaultText = lib.literalExpression "llm-agents.packages.\${system}.herdr";
      description = "herdr package (the TUI).";
    };
    desktopApp.package = lib.mkOption {
      type = lib.types.package;
      default = agentPackages.herdr-app;
      defaultText = lib.literalExpression "llm-agents.packages.\${system}.herdr-app";
      description = "herdr-app package.";
    };
    core.package = lib.mkOption {
      type = lib.types.package;
      default = agentPackages.herdr-core;
      defaultText = lib.literalExpression "llm-agents.packages.\${system}.herdr-core";
      description = "herdr-core package (`hc`).";
    };
    core.enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.desktopApp.enable;
      defaultText = lib.literalExpression "config.programs.herdr.desktopApp.enable";
      description = ''
        Install herdr-core (`hc`), the runtime behind herdr-app. The herdr
        iPhone/iPad/Android apps connect to it over SSH (`hc connect`); they do
        not work with the herdr TUI.
      '';
    };
    core.autostart = lib.mkOption {
      type = lib.types.bool;
      # GOTCHA: systemd user units exist only on Linux; Home Manager rejects them on macOS.
      default = cfg.core.enable && pkgs.stdenv.hostPlatform.isLinux;
      defaultText = lib.literalExpression "config.programs.herdr.core.enable && pkgs.stdenv.hostPlatform.isLinux";
      description = ''
        Start herdr-core when the systemd user manager starts. Pair with
        `users.users.<name>.linger = true` on NixOS so that happens at boot,
        making kept terminals come back without waiting for a client.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable { home.packages = [ cfg.package herdrPreflight ]; })
    (lib.mkIf cfg.desktopApp.enable { home.packages = [ cfg.desktopApp.package ]; })
    (lib.mkIf cfg.core.enable { home.packages = [ cfg.core.package ]; })
    (lib.mkIf (cfg.core.enable && cfg.core.autostart) {
      # `hc server start` launches the core as its own transient user unit
      # (systemd-run) and returns, so this unit is a oneshot trigger.
      systemd.user.services.herdr-core = {
        Unit = {
          Description = "Start herdr-core (hc)";
          After = [ "basic.target" ];
        };
        Service = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${cfg.core.package}/bin/hc server start";
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
