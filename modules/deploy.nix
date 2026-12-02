{
  config,
  lib,
  ...
}:
let
  backendFor = host: host.deployBackend;
  routerBackend = config.homelab.hosts.router.deployBackend;
  workstationBackend = config.homelab.hosts.lattitude.deployBackend;
  deployableHosts = lib.filterAttrs (
    name: host:
    host.migrated && !host.archived && host.includeSsh && builtins.hasAttr name config.flake.clan.machines
  ) config.homelab.hosts;
  # The hosts fleet-status reads, with the same SSH target and host key alias.
  statusHosts = builtins.toJSON (
    lib.mapAttrs (name: host: {
      target = "${host.sshUser}@${host.deployTarget}";
      alias = host.sshHostKeyAlias;
      # INVARIANT: the flake fleet-deploy builds this host from (below), so
      # fleet-status compares emerald with its worker-VM system.
      flake = if name == "emerald" then "./nix-ci-worker" else ".";
    }) deployableHosts
  );
  # VRRP router pair members for `fleet-deploy --pair` (nch-sny.54).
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

          if "$diff"; then
            workdir=$(mktemp -d)
            trap 'rm -rf -- "$workdir"' EXIT
            # WHY: read-only on the host. Only the list of active store paths
            # is fetched; nothing is copied there and nothing is activated.
            # GOTCHA: the running kernel is the booted generation's, which a
            # live switch leaves behind; compare with that, not current-system.
            ssh -o HostKeyAlias="$host_key_alias" "$target" '
              set -e
              PATH=/run/current-system/sw/bin
              readlink -f /run/booted-system/kernel
              nix-store --query --requisites /run/current-system
            ' > "$workdir/remote"
            booted_kernel=$(head -n 1 "$workdir/remote")
            tail -n +2 "$workdir/remote" > "$workdir/old"
            flake_ref=".#nixosConfigurations.$host.config.system.build.toplevel"
            # WHY: emerald's NixCI safe worker lives in the isolated ./nix-ci-worker
            # sub-flake so root flake checks stay free of the private NorfairKing/nix-ci input.
            if [[ "$host" == "emerald" && -f ./nix-ci-worker/flake.nix ]]; then
              flake_ref="./nix-ci-worker#nixosConfigurations.emerald.config.system.build.toplevel"
            fi
            toplevel=$(nix build --no-link --print-out-paths "$flake_ref")
            nix-store --query --requisites "$toplevel" > "$workdir/new"
            closure-diff "$workdir/old" "$workdir/new" \
              "$booted_kernel" "$(readlink -f "$toplevel/kernel")"
            exit 0
          fi

          if [[ "$host" == "emerald" && -f ./nix-ci-worker/flake.nix ]]; then
            # WHY: preserve the isolated NixCI safe worker VM when deploying emerald.
            command=(
              env "NIX_SSHOPTS=-o HostKeyAlias=$host_key_alias"
              nixos-rebuild switch --flake ./nix-ci-worker#emerald
              --target-host "$target" --sudo
            )
          else
            case "$backend" in
              deploy-rs) command=(${lib.getExe' inputs'.deploy-rs.packages.deploy-rs "deploy"} ".#$host") ;;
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
        pkgs.runCommand "deploy-dispatch" { } "touch $out";
    };
}
