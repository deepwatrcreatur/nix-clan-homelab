# WHY: Self-hosted Nix CI with buildbot-nix on emerald (docs/self-hosted-ci.md).
# Master + worker on emerald via host nix-daemon with desktop protections,
# Authentik OIDC authentication, Attic cache push, and GitHub App webhooks.
{ inputs, ... }:
{
  den.aspects.ci-buildbot-nix.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # INVARIANT: Reference the runtime Clan var via token-file so the Attic CI token
      # never appears in process argv (/proc/<pid>/cmdline) or a world-readable config file.
      atticConfigDir = pkgs.writeTextDir "attic/config.toml" ''
        default-server = "local"

        [servers.local]
        endpoint = "http://127.0.0.1:5001"
        token-file = "${config.clan.core.vars.generators.ci-buildbot-nix.files.attic-ci-token.path}"
      '';

      # Post-build step script that pushes successful build outputs to Attic cache-local
      atticPushScript = pkgs.writeShellScript "buildbot-attic-push" ''
        set -euo pipefail
        TOKEN_PATH="${config.clan.core.vars.generators.ci-buildbot-nix.files.attic-ci-token.path}"
        if [ ! -s "$TOKEN_PATH" ]; then
          echo "Attic CI token not found or empty at $TOKEN_PATH" >&2
          exit 1
        fi

        export XDG_CONFIG_HOME="${atticConfigDir}"

        ATTR_OUT="$1"
        if [ -e "$ATTR_OUT" ]; then
          echo "Pushing $ATTR_OUT to Attic cache-local..."
          ${pkgs.attic-client}/bin/attic push cache-local "$ATTR_OUT"
        else
          echo "Output $ATTR_OUT does not exist, skipping push"
        fi
      '';
    in
    {
      imports = [
        inputs.buildbot-nix.nixosModules.buildbot-master
        inputs.buildbot-nix.nixosModules.buildbot-worker
      ];

      # --- Clan Vars Generator ---
      clan.core.vars.generators.ci-buildbot-nix = {
        files.github-app-id = {
          secret = false;
        };
        files.github-app-private-key = { };
        files.authentik-oidc-secret = { };
        files.worker-password = { };
        files.workers-json = { };
        files.webhook-secret = { };
        files.attic-ci-token = {
          group = "buildbot-worker";
          mode = "0440";
        };

        prompts.github-app-id = {
          description = "GitHub App ID for CI (numeric)";
          type = "line";
        };
        prompts.github-app-private-key = {
          description = "GitHub App Private Key (.pem)";
          type = "multiline-hidden";
        };
        prompts.authentik-oidc-secret = {
          description = "Authentik OIDC client secret for Buildbot UI";
          type = "hidden";
        };
        prompts.attic-ci-token = {
          description = "Attic push-only CI client token";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/github-app-id" "$out/github-app-id"
          cp "$prompts/github-app-private-key" "$out/github-app-private-key"
          cp "$prompts/authentik-oidc-secret" "$out/authentik-oidc-secret"
          cp "$prompts/attic-ci-token" "$out/attic-ci-token"

          # INVARIANT: Worker password shared between master and worker.
          worker_pass="$(head -c 4096 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 32)"
          printf '%s' "$worker_pass" > "$out/worker-password"

          # INVARIANT: Master workersFile JSON format expected by buildbot-nix.
          cat <<EOF > "$out/workers-json"
[
  { "name": "emerald", "pass": "$worker_pass", "cores": 16 }
]
EOF

          # INVARIANT: Random webhook secret required by buildbot-nix github integration.
          webhook_sec="$(head -c 4096 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 32)"
          printf '%s' "$webhook_sec" > "$out/webhook-secret"
        '';
      };

      # --- Buildbot Master ---
      services.buildbot-nix.master = {
        enable = true;
        domain = "ci.deepwatercreature.com";
        enableNginx = true;
        # WHY: Reverse proxied behind split DNS / LAN Caddy; forms https:// URLs for OIDC redirects.
        useHTTPS = true;

        # WHY: Cap nix-eval-jobs at 8 to keep peak memory below buildbot-worker's
        # MemoryHigh=48G and MemoryMax=64G and avoid swap thrashing on large
        # flakes like nix-router-optimized.
        evalWorkerCount = 8;

        workersFile = config.clan.core.vars.generators.ci-buildbot-nix.files.workers-json.path;

        # WHY: Authentik OIDC authentication (docs/self-hosted-ci.md#design).
        authBackend = "oidc";
        admins = [ "deepwatrcreatur" ];
        oidc = {
          name = "Authentik";
          discoveryUrl = "https://authentik.deepwatercreature.com/application/o/buildbot/.well-known/openid-configuration";
          clientId = "buildbot";
          clientSecretFile = config.clan.core.vars.generators.ci-buildbot-nix.files.authentik-oidc-secret.path;
          scope = [
            "openid"
            "email"
            "profile"
          ];
          mapping = {
            email = "email";
            username = "preferred_username";
            full_name = "name";
            groups = null;
          };
        };

        # INVARIANT: GitHub App enabled for inbound webhooks (/change_hook/github)
        # and PR commit status reporting.
        github = {
          enable = true;
          appId = builtins.fromJSON config.clan.core.vars.generators.ci-buildbot-nix.files.github-app-id.value;
          appSecretKeyFile = config.clan.core.vars.generators.ci-buildbot-nix.files.github-app-private-key.path;
          webhookSecretFile = config.clan.core.vars.generators.ci-buildbot-nix.files.webhook-secret.path;

          # SECURITY: nix-router-optimized is public, and a fork's pull request would run
          # its own Nix code on emerald (VM tests get KVM). Restricting to the maintainer's
          # account and repos rejects untrusted fork PRs (docs/self-hosted-ci.md#untrusted-pull-requests).
          userAllowlist = [ "deepwatrcreatur" ];
          repoAllowlist = [
            "deepwatrcreatur/nix-router-optimized"
            "deepwatrcreatur/nix-clan-homelab"
            "deepwatrcreatur/nix-agent-guides"
            "deepwatrcreatur/nix-attic-infra"
            "deepwatrcreatur/nix-ssh-keys-manager"
          ];
          topic = null;
        };

        branches = {
          all = {
            matchGlob = "*";
            registerGCRoots = true;
            updateOutputs = false;
          };
        };

        postBuildSteps = [
          {
            name = "push-to-attic";
            command = [
              "${atticPushScript}"
              {
                _type = "interpolate";
                value = "result-%(prop:attr)s";
              }
            ];
            warnOnly = true;
          }
        ];
      };

      # Allow accessing Buildbot UI via either ci.* or buildbot.* hostname
      services.nginx.virtualHosts."ci.deepwatercreature.com".serverAliases = [
        "buildbot.deepwatercreature.com"
      ];

      # --- Buildbot Worker ---
      services.buildbot-nix.worker = {
        enable = true;
        name = "emerald";
        workerPasswordFile = config.clan.core.vars.generators.ci-buildbot-nix.files.worker-password.path;
        masterUrl = "tcp:host=127.0.0.1:port=9989";
        workers = 16; # Must match cores in workers-json
      };

      # --- Protecting the Desktop (docs/self-hosted-ci.md#protecting-the-desktop) ---
      # INVARIANT: Cap max-jobs and cores so CI runs do not exhaust host capacity for interactive desktop.
      # mkForce overrides nixos-base.nix's normal-priority max-jobs = "auto" and cores = 0.
      nix.settings = {
        max-jobs = lib.mkForce 6;
        cores = lib.mkForce 4;
        # GC policy: maintain disk headroom on 4TB NVMe shared with Attic store
        min-free = 10 * 1024 * 1024 * 1024; # 10 GB
        max-free = 50 * 1024 * 1024 * 1024; # 50 GB
        trusted-users = [ "buildbot-worker" ];
      };

      assertions = [
        {
          assertion = config.nix.settings.max-jobs == 6 && config.nix.settings.cores == 4;
          message = "ci-buildbot-nix requires nix.settings.max-jobs = 6 and nix.settings.cores = 4 to protect interactive desktop capacity";
        }
        {
          assertion = config.services.buildbot-nix.master.evalWorkerCount == 8;
          message = "ci-buildbot-nix requires evalWorkerCount = 8 to limit peak evaluation memory";
        }
        {
          # WHY: Keep a generous ceiling for nix-eval-jobs while still leaving
          # headroom on emerald's 128 GB RAM for the interactive desktop and Attic.
          assertion =
            config.systemd.services.nix-daemon.serviceConfig.MemoryHigh == "48G"
            && config.systemd.services.buildbot-worker.serviceConfig.MemoryHigh == "48G"
            && config.systemd.services.buildbot-worker.serviceConfig.MemoryMax == "64G";
          message = "ci-buildbot-nix requires nix-daemon MemoryHigh = 48G and buildbot-worker MemoryHigh = 48G, MemoryMax = 64G to protect interactive desktop headroom";
        }
      ];

      # Lower scheduling priority and memory ceiling to prevent desktop swap thrashing.
      systemd.services.nix-daemon.serviceConfig = {
        CPUWeight = lib.mkDefault 20;
        IOWeight = lib.mkDefault 20;
        MemoryHigh = lib.mkDefault "48G";
      };

      # WHY: nix-eval-jobs can peak high on large flakes; MemoryMax caps an
      # oversized evaluation inside this unit without starving the desktop.
      systemd.services.buildbot-worker.serviceConfig = {
        CPUWeight = lib.mkDefault 20;
        IOWeight = lib.mkDefault 20;
        MemoryHigh = lib.mkDefault "48G";
        MemoryMax = lib.mkDefault "64G";
      };

      # WHY: Web UI is accessible on LAN and Tailscale (docs/self-hosted-ci.md#polling-no-inbound-access).
      networking.firewall.allowedTCPPorts = [ 80 ];
    };
}
