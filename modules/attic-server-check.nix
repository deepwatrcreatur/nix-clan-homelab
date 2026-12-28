# Verify Attic server initialization and Buildbot cache-tier isolation:
# 1. attic-init uses loopback so early-boot setup does not depend on LAN DNS
#    (docs/emerald-migration.md).
# 2. cache-local (public, trusted) and cache-untrusted (private, 3-day retention)
#    are separated, with a dedicated cache-untrusted-only token and fail-closed
#    Buildbot branch/event routing (nch-sny.125).
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      emerald = config.flake.nixosConfigurations.emerald.config;
      init = emerald.systemd.services.attic-init;
      # WHY: builtins.match drops string context; re-add it so the dir is in the sandbox.
      configHome = lib.addContextFrom init.script (
        lib.head (builtins.match ''.*export XDG_CONFIG_HOME="([^"]+)".*'' init.script)
      );

      tokenSvc = emerald.systemd.services.attic-ci-untrusted-token;
      tokenTimer = emerald.systemd.timers.attic-ci-untrusted-token;
      tokenToml = lib.addContextFrom tokenSvc.script (
        lib.head (builtins.match ''.*-f (/nix/store/[0-9a-z]+-attic-ci-token-server\.toml).*'' tokenSvc.script)
      );

      pushSteps = lib.filter (s: s.name == "push-to-attic") emerald.services.buildbot-nix.master.postBuildSteps;
      pushStep = lib.head pushSteps;
      pushBin = lib.head pushStep.command;
      pushArgValues = map (a: if builtins.isAttrs a then a.value else a) (lib.tail pushStep.command);

      linuxSubstituters = lib.concatMap (
        cfg: cfg.config.nix.settings.substituters or [ ]
      ) (lib.attrValues config.flake.nixosConfigurations);
      darwinSubstituters = lib.concatMap (
        cfg: cfg.config.nix.settings.substituters or [ ]
      ) (lib.attrValues (config.flake.darwinConfigurations or { }));
      allSubstituters = linuxSubstituters ++ darwinSubstituters;
      leakedUntrusted = lib.filter (lib.hasInfix "cache-untrusted") allSubstituters;
    in
    {
      checks.attic-init-loopback = pkgs.runCommand "attic-init-loopback" { } ''
        cfg=${configHome}/attic/config.toml
        grep -Eq '^endpoint = "http://(127\.0\.0\.1|localhost|\[::1\]):5001/?"$' "$cfg" || {
          echo "attic-init endpoint is not loopback:"; cat "$cfg"; exit 1
        }
        touch $out
      '';

      checks.attic-cache-tiers =
        assert lib.assertMsg (lib.length pushSteps == 1)
          "emerald: expected exactly one push-to-attic Buildbot postBuildStep";
        assert lib.assertMsg (pushArgValues == [
          "result-%(prop:attr)s"
          "%(prop:event)s"
          "%(prop:branch)s"
          "%(prop:default_branch)s"
        ]) "emerald: push-to-attic must pass attr output, event, branch, and default_branch";
        assert lib.assertMsg (lib.hasInfix "attic cache create cache-untrusted" init.script)
          "emerald: attic-init must create cache-untrusted";
        assert lib.assertMsg (lib.hasInfix "--private" init.script && lib.hasInfix ''--retention-period "3 days"'' init.script)
          "emerald: attic-init must configure cache-untrusted as private with 3-day retention";
        assert lib.assertMsg (
          lib.hasInfix "--pull cache-untrusted" tokenSvc.script
          && lib.hasInfix "--push cache-untrusted" tokenSvc.script
          && !(lib.hasInfix "cache-local" tokenSvc.script)
        ) "emerald: attic-ci-untrusted-token must only grant access to cache-untrusted";
        assert lib.assertMsg (tokenTimer.timerConfig.OnCalendar == "weekly")
          "emerald: attic-ci-untrusted-token timer must refresh weekly";
        assert lib.assertMsg (leakedUntrusted == [ ])
          "fleet substituters must never trust cache-untrusted: ${lib.concatStringsSep ", " leakedUntrusted}";
        pkgs.runCommand "attic-cache-tiers-check"
          {
            nativeBuildInputs = [
              pkgs.jq
              pkgs.openssl
            ];
            atticadm = "${emerald.services.atticd.package}/bin/atticadm";
            inherit pushBin tokenToml;
          }
          ''
            set -euo pipefail

            # 1. Verify atticadm parses the generated server TOML and mints claims
            # strictly limited to cache-untrusted.
            test_key="$(openssl genrsa 2048 2>/dev/null | base64 -w0)"
            claims="$(ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64="$test_key" \
              "$atticadm" -f "$tokenToml" make-token \
              --sub buildbot-untrusted --validity 30d \
              --pull cache-untrusted --push cache-untrusted --dump-claims)"
            printf '%s\n' "$claims" | jq -e '
              .sub == "buildbot-untrusted"
              and .["https://jwt.attic.rs/v1"].caches == {"cache-untrusted": {"r": 1, "w": 1}}
            ' >/dev/null

            # 2. Exercise fail-closed routing in buildbot-attic-push across trusted
            # and untrusted event/branch combinations.
            mkdir -p work/trusted-cfg work/untrusted-cfg
            touch work/result-foo
            printf 'trusted-tok' > work/trusted.tok
            printf 'untrusted-tok' > work/untrusted.tok

            cat > work/fake-attic <<'EOF'
            #!/bin/sh
            printf '%s|%s\n' "$XDG_CONFIG_HOME" "$*" > "$OUT_FILE"
            EOF
            chmod +x work/fake-attic

            run_case() {
              expected_cfg="$1"
              expected_cache="$2"
              shift 2
              OUT_FILE="$PWD/work/case.out" \
                ATTIC_BIN="$PWD/work/fake-attic" \
                TRUSTED_TOKEN_PATH="$PWD/work/trusted.tok" \
                UNTRUSTED_TOKEN_PATH="$PWD/work/untrusted.tok" \
                TRUSTED_CONFIG_DIR="$PWD/work/trusted-cfg" \
                UNTRUSTED_CONFIG_DIR="$PWD/work/untrusted-cfg" \
                "$pushBin" "$PWD/work/result-foo" "$@"
              got="$(cat "$PWD/work/case.out")"
              want="$expected_cfg|push $expected_cache $PWD/work/result-foo"
              if [ "$got" != "$want" ]; then
                echo "routing mismatch for ($*): got '$got', want '$want'" >&2
                exit 1
              fi
            }

            run_case "$PWD/work/trusted-cfg" cache-local push main main
            run_case "$PWD/work/trusted-cfg" cache-local push refs/heads/main main
            run_case "$PWD/work/untrusted-cfg" cache-untrusted pull_request main main
            run_case "$PWD/work/untrusted-cfg" cache-untrusted pull_request refs/pull/241/merge main
            run_case "$PWD/work/untrusted-cfg" cache-untrusted push feat/something main
            run_case "$PWD/work/untrusted-cfg" cache-untrusted "" "" ""

            touch "$out"
          '';
    };
}
