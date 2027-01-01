# Verifies agent-fleet-ops is enabled across all four coding workstations
# (emerald, phoenix, pyrite, amethyst) and that agent-fleet-ops-register links
# the shared skill and registers AFO.md idempotently without disturbing RTK.md
# or existing user rules (modules/_hm/workstation-developer/agent-fleet-ops.nix).
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      emeraldHome = config.flake.nixosConfigurations.emerald.config.home-manager.users.deepwatrcreatur;
      phoenixHome = config.flake.nixosConfigurations.phoenix.config.home-manager.users.deepwatrcreatur;
      pyriteHome = config.flake.darwinConfigurations.pyrite.config.home-manager.users.deepwatrcreatur;
      amethystHome = config.flake.darwinConfigurations.amethyst.config.home-manager.users.deepwatrcreatur;
      cfg = phoenixHome.programs.agent-fleet-ops;
    in
    {
      checks.agent-fleet-ops =
        assert emeraldHome.programs.agent-fleet-ops.enable;
        assert phoenixHome.programs.agent-fleet-ops.enable;
        assert pyriteHome.programs.agent-fleet-ops.enable;
        assert amethystHome.programs.agent-fleet-ops.enable;
        pkgs.runCommand "agent-fleet-ops"
          {
            nativeBuildInputs = [ cfg.registerPackage ];
          }
          ''
            set -euo pipefail
            export HOME=$PWD/home
            mkdir -p "$HOME/.claude" "$HOME/.codex" "$HOME/.gemini"
            printf '@RTK.md\n' > "$HOME/.claude/CLAUDE.md"
            chmod 600 "$HOME/.claude/CLAUDE.md"
            printf '@%s/.codex/RTK.md\n@%s/.codex/AFO.md\n' "$HOME" "$HOME" > "$HOME/.codex/AGENTS.md"
            printf '# Command output\nkeep me\n' > "$HOME/.gemini/GEMINI.md"

            agent-fleet-ops-register ${cfg.package}

            test -L "$HOME/.agents/skills/agent-fleet-ops"
            test -f "$HOME/.agents/skills/agent-fleet-ops/SKILL.md"
            test -f "$HOME/.gemini/skills/agent-fleet-ops/SKILL.md"
            test -f "$HOME/.claude/skills/agent-fleet-ops/SKILL.md"
            test -f "$HOME/.codex/skills/agent-fleet-ops/SKILL.md"

            grep -qx '@RTK.md' "$HOME/.claude/CLAUDE.md"
            grep -qx '@AFO.md' "$HOME/.claude/CLAUDE.md"
            test "$(stat -c %a "$HOME/.claude/CLAUDE.md")" = 600
            grep -q 'afo-run' "$HOME/.claude/AFO.md"

            grep -qx "@$HOME/.codex/RTK.md" "$HOME/.codex/AGENTS.md"
            ! grep -qx "@$HOME/.codex/AFO.md" "$HOME/.codex/AGENTS.md"
            grep -q 'afo-owned: BEGIN' "$HOME/.codex/AGENTS.md"
            grep -q 'afo-exec-block' "$HOME/.codex/AGENTS.md"
            grep -q 'afo-exec-block' "$HOME/.codex/AFO.md"

            grep -qx 'keep me' "$HOME/.gemini/GEMINI.md"
            grep -q 'afo-owned: BEGIN' "$HOME/.gemini/GEMINI.md"
            grep -q 'afo-wasm-worker' "$HOME/.gemini/GEMINI.md"

            # Second run must be idempotent and leave unchanged files untouched.
            touch -d @0 "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "$HOME/.gemini/GEMINI.md"
            agent-fleet-ops-register ${cfg.package}
            test "$(stat -c %Y "$HOME/.claude/CLAUDE.md")" = 0
            test "$(stat -c %Y "$HOME/.codex/AGENTS.md")" = 0
            test "$(stat -c %Y "$HOME/.gemini/GEMINI.md")" = 0

            # Installed CLI tools must be executable.
            for tool in afo-run afo-board afo-exec-block afo-wasm-worker afo-beam-worker afo-dst afo-osc7501-stream; do
              "${cfg.package}/bin/$tool" --help >/dev/null
            done

            touch "$out"
          '';
    };
}
