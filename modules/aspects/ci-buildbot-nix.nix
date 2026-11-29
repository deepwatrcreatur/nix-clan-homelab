# WHY: Self-hosted Nix CI with buildbot-nix on emerald (docs/self-hosted-ci.md).
# Clan vars generators for CI secrets: GitHub App, Authentik OIDC, worker auth, Attic CI token.
{ ... }:
{
  den.aspects.ci-buildbot-nix.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      clan.core.vars.generators.ci-buildbot-nix = {
        files.github-app-id = {
          secret = false;
        };
        files.github-app-private-key = { };
        files.authentik-oidc-secret = { };
        files.worker-password = { };
        files.workers-json = { };
        files.webhook-secret = { };
        files.attic-ci-token = { };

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
    };
}
