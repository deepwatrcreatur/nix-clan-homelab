{
  config,
  lib,
  ...
}:
let
  backendFor = host: host.deployBackend;
  routerBackend = config.homelab.hosts.elitedesk.deployBackend;
  workstationBackend = config.homelab.hosts.lattitude.deployBackend;
  emeraldDeployFlake = config.homelab.hosts.emerald.deployFlake;
  deployableHosts = lib.filterAttrs (
    name: host: host.isDeployable && builtins.hasAttr name config.flake.clan.machines
  ) config.homelab.hosts;
  expectedDispatch = builtins.toJSON (
    lib.mapAttrs (_: host: {
      backend = backendFor host;
      target = "${host.sshUser}@${host.deployTarget}";
      alias = host.sshHostKeyAlias;
      deployFlake = if host.deployFlake == null then "" else host.deployFlake;
    }) deployableHosts
  );
  nonDeployableNames = builtins.toJSON (
    builtins.attrNames (
      lib.filterAttrs (name: _: !(builtins.hasAttr name deployableHosts)) config.homelab.hosts
    )
  );
  # The hosts fleet-status reads, with the same SSH target, host key alias,
  # and optional sub-flake path as fleet-deploy.
  statusHosts = builtins.toJSON (
    lib.mapAttrs (name: host: {
      target = "${host.sshUser}@${host.deployTarget}";
      alias = host.sshHostKeyAlias;
      deployFlake = host.deployFlake;
      # WHY: selects darwinConfigurations and the launchd facts (scripts/fleet-status.py).
      class = if host.kind == "darwin" then "darwin" else "nixos";
    }) deployableHosts
  );
  darwinHostNames = lib.attrNames (lib.filterAttrs (_: host: host.kind == "darwin") deployableHosts);
  # VRRP members for `fleet-deploy --pair` (nch-sny.54); ha-rollout refuses
  # anything but exactly two, so a lone member deploys with plain fleet-deploy.
  vrrpPairHosts = builtins.toJSON (
    lib.mapAttrs
      (name: host: {
        inherit name;
        target = "${host.sshUser}@${host.deployTarget}";
        alias = host.sshHostKeyAlias;
      })
      (lib.filterAttrs (_: host: host.router != null && host.router.mode == "vrrp") deployableHosts)
  );
  backendCases = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (name: host: ''
      ${lib.escapeShellArg name})
        backend=${backendFor host}
        target=${lib.escapeShellArg "${host.sshUser}@${host.deployTarget}"}
        # WHY: same certificate check as clan's targetHost (modules/clan.nix).
        host_key_alias=${lib.escapeShellArg host.sshHostKeyAlias}
        deploy_flake=${lib.escapeShellArg (if host.deployFlake == null then "" else host.deployFlake)}
        ;;
    '') deployableHosts
  );
in
{
  perSystem =
    {
      config,
      inputs',
      pkgs,
      ...
    }:
    let
      closureDiff = pkgs.writeScriptBin "closure-diff" (
        "#!${lib.getExe pkgs.python3}\n" + builtins.readFile ../scripts/closure-diff.py
      );
      deployHealth = pkgs.writeScriptBin "deploy-health" (
        "#!${lib.getExe pkgs.python3}\n" + builtins.readFile ../scripts/deploy-health.py
      );
      haRollout = pkgs.writeScriptBin "ha-rollout" (
        "#!${lib.getExe pkgs.python3}\n" + builtins.readFile ../scripts/ha-rollout.py
      );
    in
    {
      # GOTCHA: not `deploy`: `.#deploy` would then resolve to this package
      # instead of the top-level deploy-rs output, and deploy-rs breaks.
      packages.fleet-deploy = pkgs.writeShellApplication {
        name = "fleet-deploy";
        # GOTCHA: ssh and nix come from the caller's PATH, like the deploy
        # backends', so the operator's SSH setup and Nix version apply.
        runtimeInputs = [
          closureDiff
          deployHealth
          haRollout
          pkgs.coreutils
        ];
        text = ''
          usage() {
            printf 'Usage: fleet-deploy [--dry-run | --diff | --no-check] <host>\n' >&2
            printf '       fleet-deploy --pair [--dry-run] [--hold-minutes N] [--no-handback] [--no-v6-probe]\n' >&2
            exit 2
          }

          if [[ "''${1:-}" == "--pair" ]]; then
            shift
            HA_ROLLOUT_HOSTS=${lib.escapeShellArg vrrpPairHosts} \
              HA_ROLLOUT_DEPLOY="$0" \
              HA_ROLLOUT_CURL="''${HA_ROLLOUT_CURL:-${lib.getExe pkgs.curl}}" \
              exec ha-rollout "$@"
          fi

          dry_run=false
          diff=false
          check=true
          host=""
          for arg; do
            case $arg in
              --dry-run) dry_run=true ;;
              --diff) diff=true ;;
              --no-check) check=false ;;
              -*) usage ;;
              *) [[ -z $host ]] || usage; host=$arg ;;
            esac
          done
          [[ -n $host ]] || usage
          if "$dry_run" && "$diff"; then usage; fi

          case "$host" in
            ${backendCases}
            *) printf 'Host %s is not a migrated Clan machine.\n' "$host" >&2; exit 1 ;;
          esac

          # GOTCHA: --diff builds the system here, and an x86_64-linux machine
          # cannot build nix-darwin; clan builds the Macs on the Mac itself.
          darwin_hosts=" ${lib.concatStringsSep " " darwinHostNames} "
          if "$diff" && [[ $darwin_hosts == *" $host "* ]]; then
            printf -- '--diff cannot build %s (nix-darwin) on this machine; on the Mac run:\n' "$host" >&2
            printf '  nix build .#darwinConfigurations.%s.system && nix store diff-closures /run/current-system ./result\n' "$host" >&2
            exit 1
          fi

          # WHY: resolve repo-relative sub-flakes from the git root so invoking
          # fleet-deploy outside the repo root cannot silently miss a sub-flake.
          repo_root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
          flake_dir=""
          if [[ -n "$deploy_flake" ]]; then
            flake_dir="$repo_root/$deploy_flake"
            # INVARIANT: fail closed if a host's required sub-flake is missing;
            # never silently fall back to the root flake (e.g. omitting emerald's NixCI worker).
            if [[ ! -f "$flake_dir/flake.nix" ]]; then
              printf 'Host %s requires sub-flake %s/flake.nix (refusing to fall back to root flake).\n' \
                "$host" "$flake_dir" >&2
              exit 1
            fi
          fi

          if "$diff"; then
            workdir=$(mktemp -d)
            trap 'rm -rf -- "$workdir"' EXIT
            # WHY: read-only on the host. Only the list of active store paths
            # is fetched; nothing is copied there and nothing is activated.
            # GOTCHA: the running kernel is the booted generation's, which a
            # live switch leaves behind; compare with that, not current-system.
            # Containers run their host's kernel, so report "container" there
            # instead of a kernel path (nch-gdw).
            ssh -o HostKeyAlias="$host_key_alias" "$target" '
              set -e
              PATH=/run/current-system/sw/bin
              if systemd-detect-virt --container --quiet; then
                echo container
              else
                readlink -f /run/booted-system/kernel
              fi
              nix-store --query --requisites /run/current-system
            ' > "$workdir/remote"
            booted_kernel=$(head -n 1 "$workdir/remote")
            tail -n +2 "$workdir/remote" > "$workdir/old"
            if [[ -n "$flake_dir" ]]; then
              toplevel=$(nix build --no-link --print-out-paths \
                --override-input homelab "path:$repo_root" \
                "$flake_dir#nixosConfigurations.$host.config.system.build.toplevel")
            else
              toplevel=$(nix build --no-link --print-out-paths \
                "$repo_root#nixosConfigurations.$host.config.system.build.toplevel")
            fi
            nix-store --query --requisites "$toplevel" > "$workdir/new"
            if [[ "$booted_kernel" == container ]]; then
              closure-diff "$workdir/old" "$workdir/new"
              printf 'Container: it runs its host'"'"'s kernel, so no reboot is needed for a kernel change.\n'
            else
              closure-diff "$workdir/old" "$workdir/new" \
                "$booted_kernel" "$(readlink -f "$toplevel/kernel")"
            fi
            exit 0
          fi

          if [[ -n "$flake_dir" ]]; then
            # WHY: sub-flake hosts (e.g. emerald with ./nix-ci-worker) deploy
            # through nixos-rebuild with homelab pinned to the current checkout.
            command=(
              env "NIX_SSHOPTS=-o HostKeyAlias=$host_key_alias"
              nixos-rebuild switch --flake "$flake_dir#$host"
              --override-input homelab "path:$repo_root"
              --target-host "$target" --sudo
            )
          else
            case "$backend" in
              deploy-rs) command=(${lib.getExe' inputs'.deploy-rs.packages.deploy-rs "deploy"} "$repo_root#$host") ;;
              clan) command=(clan-admin machines update "$host") ;;
            esac
          fi

          if "$dry_run"; then
            printf '%q' "''${command[0]}"
            printf ' %q' "''${command[@]:1}"
            printf '\n'
            exit 0
          fi
          if ! "$check"; then
            exec "''${command[@]}"
          fi

          # WHY: clan machines update has no post-activation check
          # (clan-core #3078); deploy-rs's magic rollback only proves SSH
          # still works. Compare failed units with a snapshot from before, so
          # a unit that was already failing does not fail every deploy.
          # INVARIANT: the rollback is printed, never run.
          snapshot=$(mktemp)
          trap 'rm -f -- "$snapshot"' EXIT
          deploy-health before "$host_key_alias" "$target" > "$snapshot" || {
            printf 'Use --no-check to deploy without the health check.\n' >&2
            exit 1
          }
          deploy_status=0
          "''${command[@]}" || deploy_status=$?
          health_status=0
          deploy-health after "$host_key_alias" "$target" "$snapshot" || health_status=$?
          if (( deploy_status != 0 )); then
            printf 'Deploy exited %s.\n' "$deploy_status" >&2
            exit "$deploy_status"
          fi
          exit "$health_status"
        '';
      };

      # Read-only: which hosts lag this checkout, need a reboot or have failed
      # units (nch-a9a.3). ssh and nix come from the caller's PATH.
      packages.fleet-status = pkgs.writeShellApplication {
        name = "fleet-status";
        text = ''
          FLEET_STATUS_HOSTS=${lib.escapeShellArg statusHosts} \
            exec ${lib.getExe pkgs.python3} ${../scripts/fleet-status.py} "$@"
        '';
      };

      checks.fleet-status = pkgs.runCommand "fleet-status" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../checks/fleet-status.py} ${../scripts/fleet-status.py}
        touch $out
      '';

      checks.deploy-health = pkgs.runCommand "deploy-health" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../checks/deploy-health.py} ${../scripts/deploy-health.py} \
          ${lib.getExe config.packages.fleet-deploy}
        touch $out
      '';

      checks.ha-rollout = pkgs.runCommand "ha-rollout" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../checks/ha-rollout.py} ${../scripts/ha-rollout.py} \
          ${lib.getExe config.packages.fleet-deploy}
        touch $out
      '';

      # INVARIANT: deploy-health and fleet-status judge launchd jobs alike.
      checks.launchd-failed-rule =
        pkgs.runCommand "launchd-failed-rule" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python3 - ${../scripts/deploy-health.py} ${../scripts/fleet-status.py} <<'EOF'
          import runpy, sys
          rules = [runpy.run_path(p, run_name="check")["DARWIN_FAILED"] for p in sys.argv[1:]]
          assert rules[0] == rules[1], "DARWIN_FAILED differs between deploy-health and fleet-status"
          EOF
          touch $out
        '';

      checks.closure-diff = pkgs.runCommand "closure-diff" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../checks/closure-diff.py} ${../scripts/closure-diff.py}
        touch $out
      '';

      checks.flake-update-diff =
        pkgs.runCommand "flake-update-diff" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python3 ${../checks/flake-update-diff.py} ${../scripts/flake-update-diff.py} \
            ${../scripts/closure-diff.py}
          touch $out
        '';

      checks.deploy-dispatch =
        assert routerBackend == "deploy-rs";
        assert workstationBackend == "clan";
        assert emeraldDeployFlake == null;
        pkgs.runCommand "deploy-dispatch" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python3 - ${lib.getExe config.packages.fleet-deploy} \
            ${pkgs.writeText "expected-dispatch.json" expectedDispatch} \
            ${pkgs.writeText "non-deployable.json" nonDeployableNames} <<'EOF'
          import json
          import re
          import sys

          script = open(sys.argv[1], encoding="utf-8").read()
          expected = json.load(open(sys.argv[2], encoding="utf-8"))
          non_deployable = json.load(open(sys.argv[3], encoding="utf-8"))

          m = re.search(r'case "\$host" in\n(.*?)\n\s*\*\)', script, re.S)
          assert m, "could not find host dispatch case table in fleet-deploy"
          body = m.group(1)

          actual = {}
          pat = re.compile(
              r"^\s*'?([a-zA-Z0-9._-]+)'?\)\n"
              r"\s*backend=([^\n]+)\n"
              r"\s*target='?([^'\n]+)'?\n"
              r"(?:\s*#[^\n]*\n)*"
              r"\s*host_key_alias='?([^'\n]+)'?\n"
              r"\s*deploy_flake='?([^'\n]*)'?\n"
              r"\s*;;",
              re.M,
          )
          for name, backend, target, alias, df in pat.findall(body):
              actual[name] = {
                  "backend": backend.strip(),
                  "target": target.strip(),
                  "alias": alias.strip(),
                  "deployFlake": df.strip(),
              }

          assert actual == expected, f"dispatch mismatch:\nactual={actual}\nexpected={expected}"
          for name in non_deployable:
              assert name not in actual, f"non-deployable host {name} leaked into fleet-deploy"
          print(f"deploy-dispatch verified {len(actual)} deployable hosts")
          EOF
          touch $out
        '';
    };
}
