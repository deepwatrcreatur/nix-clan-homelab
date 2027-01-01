# Scoped flake.lock updates for floating input groups (nch-sny.108).
# WHY: wraps native `nix flake update` over named risk-tier groups so frequent
# bumps (coding agents) stay one command without risking core framework or
# router pins, while keeping flake.lock, follows, GC roots (flake-inputs.nix),
# and workstation flake-registry intact (ADR 0003, ADR 0007).
{ inputs, lib, ... }:
let
  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  rootEdges = lock.nodes.${lock.root}.inputs;

  # INVARIANT: core framework, OS pins, and router/identity services never enter
  # floating update groups; bump them explicitly in their own reviewed PRs.
  protectedInputs = [
    "buildbot-nix"
    "clan-core"
    "declarative-runtime"
    "den"
    "deploy-rs"
    "flake-parts"
    "home-manager"
    "import-tree"
    "nix-authentik"
    "nix-darwin"
    "nix-router-optimized"
    "nix-semaphore"
    "nixpkgs"
    "nixpkgs-darwin"
  ];

  # Pilot group: add further groups only after this one proves its keep.
  groups = {
    agents = {
      description = "Floating coding-agent and developer TUI inputs";
      inputs = [
        "agent-fleet-ops"
        "agent-roundtable"
        "dmux-flake"
        "fnox"
        "hunk"
        "hunk-darwin"
        "llm-agents"
        "nix-cmux-tui"
        "nix-deepseek-harness"
        "nix-frankenterm"
        "nix-markit"
        "qmd"
      ];
    };
  };

  allGroupInputs = lib.concatMap (g: g.inputs) (lib.attrValues groups);

  originalFor =
    name:
    let
      edge = rootEdges.${name};
    in
    if builtins.isString edge then lock.nodes.${edge}.original or { } else { };

  missingInputs = lib.filter (name: !(builtins.hasAttr name inputs && builtins.hasAttr name rootEdges)) allGroupInputs;
  missingProtected = lib.filter (name: !(builtins.hasAttr name inputs)) protectedInputs;
  leakedProtected = lib.filter (name: lib.elem name protectedInputs) allGroupInputs;
  shaPinnedMembers = lib.filter (name: (originalFor name) ? rev) allGroupInputs;
  tagPinnedMembers = lib.filter (
    name: lib.hasPrefix "v" ((originalFor name).ref or "")
  ) allGroupInputs;
  emptyGroups = lib.attrNames (lib.filterAttrs (_: g: g.inputs == [ ]) groups);

  listLines = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: group:
      "printf '%s\\t%s\\n  %s\\n' ${lib.escapeShellArg name} ${lib.escapeShellArg group.description} ${lib.escapeShellArg (lib.concatStringsSep " " group.inputs)}"
    ) groups
  );

  groupCases = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (name: group: ''
      ${lib.escapeShellArg name})
        group_inputs=(${lib.concatMapStringsSep " " lib.escapeShellArg group.inputs})
        ;;
    '') groups
  );
in
{
  perSystem =
    { config, pkgs, ... }:
    {
      packages.flake-update = pkgs.writeShellApplication {
        name = "flake-update";
        # GOTCHA: nix comes from the caller's PATH so the host's Nix version,
        # access tokens, and substituter config apply (same as fleet-deploy).
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          usage() {
            printf 'Usage: flake-update [--dry-run] <group>\n' >&2
            printf '       flake-update --list\n' >&2
            exit 2
          }

          dry_run=0
          list_only=0
          group=""

          while [ "$#" -gt 0 ]; do
            case "$1" in
              --dry-run)
                dry_run=1
                ;;
              --list)
                list_only=1
                ;;
              -h|--help)
                usage
                ;;
              -*)
                printf 'flake-update: unknown option: %s\n' "$1" >&2
                usage
                ;;
              *)
                if [ -n "$group" ]; then
                  printf 'flake-update: expected one group, got extra argument: %s\n' "$1" >&2
                  usage
                fi
                group="$1"
                ;;
            esac
            shift
          done

          if [ "$list_only" -eq 1 ]; then
            if [ -n "$group" ] || [ "$dry_run" -eq 1 ]; then
              printf 'flake-update: --list cannot be combined with other arguments\n' >&2
              usage
            fi
            ${listLines}
            exit 0
          fi

          if [ -z "$group" ]; then
            usage
          fi

          group_inputs=()
          case "$group" in
            ${groupCases}
            *)
              printf 'flake-update: unknown group: %s\n' "$group" >&2
              printf 'Run "flake-update --list" to see configured groups.\n' >&2
              exit 2
              ;;
          esac

          nix_bin="''${NIX:-nix}"
          if [ "$dry_run" -eq 1 ]; then
            printf '%q flake update' "$nix_bin"
            printf ' %q' "''${group_inputs[@]}"
            printf '\n'
            exit 0
          fi

          if [ ! -f flake.nix ] || [ ! -f flake.lock ]; then
            printf 'flake-update: run from the flake root (flake.nix and flake.lock not found in %s)\n' "$PWD" >&2
            exit 1
          fi

          exec "$nix_bin" flake update "''${group_inputs[@]}"
        '';
      };

      apps = lib.mapAttrs' (
        name: group:
        lib.nameValuePair "update-${name}" {
          type = "app";
          meta.description = "Update ${name} flake inputs (${group.description})";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-${name}";
              text = ''
                exec ${lib.getExe config.packages.flake-update} "$@" ${lib.escapeShellArg name}
              '';
            }
          );
        }
      ) groups;

      checks.flake-update-groups =
        assert lib.assertMsg (emptyGroups == [ ])
          "flake-update-groups: empty groups: ${lib.concatStringsSep ", " emptyGroups}";
        assert lib.assertMsg (missingInputs == [ ])
          "flake-update-groups: inputs missing from flake.nix/flake.lock: ${lib.concatStringsSep ", " missingInputs}";
        assert lib.assertMsg (missingProtected == [ ])
          "flake-update-groups: protectedInputs missing from flake.nix: ${lib.concatStringsSep ", " missingProtected}";
        assert lib.assertMsg (leakedProtected == [ ])
          "flake-update-groups: protected inputs cannot be in floating groups: ${lib.concatStringsSep ", " leakedProtected}";
        assert lib.assertMsg (shaPinnedMembers == [ ])
          "flake-update-groups: SHA-pinned inputs cannot be in floating groups: ${lib.concatStringsSep ", " shaPinnedMembers}";
        assert lib.assertMsg (tagPinnedMembers == [ ])
          "flake-update-groups: tag-pinned inputs cannot be in floating groups: ${lib.concatStringsSep ", " tagPinnedMembers}";
        pkgs.runCommand "flake-update-groups-check"
          {
            flakeUpdate = lib.getExe config.packages.flake-update;
            updateAgents = config.apps.update-agents.program;
            expectedMembers = lib.concatStringsSep " " groups.agents.inputs;
          }
          ''
            set -euo pipefail

            # --list reports configured groups and members.
            "$flakeUpdate" --list > list.out
            grep -q '^agents	' list.out
            grep -q "llm-agents" list.out
            grep -q "agent-roundtable" list.out

            # --dry-run prints the exact command via both interfaces.
            dry="$("$flakeUpdate" --dry-run agents)"
            dry_app="$("$updateAgents" --dry-run)"
            test "$dry" = "nix flake update $expectedMembers"
            test "$dry_app" = "$dry"

            # Unknown groups and invalid flag combinations fail.
            ! "$flakeUpdate" nonexistent 2>/dev/null
            ! "$flakeUpdate" --list agents 2>/dev/null
            ! "$flakeUpdate" --dry-run 2>/dev/null

            # Refuses to run outside a flake root.
            mkdir -p empty-dir
            ! (cd empty-dir && NIX=/bin/true "$flakeUpdate" agents 2>/dev/null)

            # Live execution path passes exact members to nix flake update.
            mkdir -p fake-repo fake-bin
            touch fake-repo/flake.nix fake-repo/flake.lock
            cat > fake-bin/fake-nix <<'EOF'
            #!/bin/sh
            printf '%s\n' "$@" > "$NIX_ARGS_OUT"
            EOF
            chmod +x fake-bin/fake-nix
            (
              cd fake-repo
              NIX="$PWD/../fake-bin/fake-nix" NIX_ARGS_OUT="$PWD/../args.out" "$flakeUpdate" agents
            )
            printf 'flake\nupdate\n' > expected-args.out
            for member in $expectedMembers; do
              printf '%s\n' "$member" >> expected-args.out
            done
            diff -u expected-args.out args.out

            touch "$out"
          '';
    };
}
