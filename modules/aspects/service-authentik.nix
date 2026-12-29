# WHY: Native Authentik identity provider aspect for authentik-host (nch-sny.17),
# consolidating unified's authentik-native, authentik-paperless-oidc (migrated from
# agenix + runtime Python extractor to direct Clan vars), and authentik-proxy-forward-auth.
{ inputs, ... }:
{
  den.aspects.service-authentik.nixos =
    { config, pkgs, ... }:
    let
      oidcVars = config.clan.core.vars.generators.authentik-paperless-oidc.files;
      buildbotOidcVars = config.clan.core.vars.generators.authentik-buildbot-oidc.files;
      userVars = config.clan.core.vars.generators.authentik-users.files;

      proxyForwardAuthYaml = pkgs.writeText "proxy-forward-auth.yaml" ''
        version: 1
        metadata:
          name: Homelab and Status Forward Auth Providers
        entries:
          - model: authentik_providers_proxy.proxyprovider
            id: homelab_provider
            identifiers:
              name: homelab-proxy
            attrs:
              authorization_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
              invalidation_flow: !Find [authentik_flows.flow, [slug, default-provider-invalidation-flow]]
              mode: forward_single
              external_host: https://homelab.deepwatercreature.com
              # WHY: an open dashboard polls the API; with the 1 h default its
              # checks hit the login redirect and every host shows down (nch-k9hf).
              access_token_validity: days=7
          - model: authentik_core.application
            identifiers:
              slug: homelab
            attrs:
              provider: !KeyOf homelab_provider
              name: Homelab Dashboard
              meta_launch_url: https://homelab.deepwatercreature.com/
          - model: authentik_providers_proxy.proxyprovider
            id: status_provider
            identifiers:
              name: status-proxy
            attrs:
              authorization_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
              invalidation_flow: !Find [authentik_flows.flow, [slug, default-provider-invalidation-flow]]
              mode: forward_single
              external_host: https://status.deepwatercreature.com
              # WHY: an open dashboard polls the API; with the 1 h default its
              # checks hit the login redirect and every host shows down (nch-k9hf).
              access_token_validity: days=7
          - model: authentik_core.application
            identifiers:
              slug: status
            attrs:
              provider: !KeyOf status_provider
              name: Fleet Status (Gatus)
              meta_launch_url: https://status.deepwatercreature.com/
          - model: authentik_providers_proxy.proxyprovider
            id: iventoy_provider
            identifiers:
              name: iventoy-proxy
            attrs:
              authorization_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
              invalidation_flow: !Find [authentik_flows.flow, [slug, default-provider-invalidation-flow]]
              mode: forward_single
              external_host: https://iventoy.deepwatercreature.com
          - model: authentik_core.application
            identifiers:
              slug: iventoy
            attrs:
              provider: !KeyOf iventoy_provider
              name: iVentoy PXE
              meta_launch_url: https://iventoy.deepwatercreature.com/
          - model: authentik_outposts.outpost
            identifiers:
              name: authentik Embedded Outpost
            attrs:
              providers:
                - !KeyOf homelab_provider
                - !KeyOf status_provider
                - !KeyOf iventoy_provider
      '';
    in
    {
      imports = [
        inputs.nix-authentik.nixosModules.default
      ];

      # SECURITY: Per-machine OIDC client credentials for Paperless NGX, owned directly
      # by the authentik service user (no root runtime extraction script needed).
      clan.core.vars.generators.authentik-paperless-oidc = {
        files.client-id = {
          owner = "authentik";
          group = "authentik";
          mode = "0400";
        };
        files.client-secret = {
          owner = "authentik";
          group = "authentik";
          mode = "0400";
        };

        prompts.client-id = {
          description = "Authentik OIDC client_id for Paperless NGX";
          type = "hidden";
        };
        prompts.client-secret = {
          description = "Authentik OIDC client_secret for Paperless NGX";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/client-id" "$out/client-id"
          cp "$prompts/client-secret" "$out/client-secret"
        '';
      };

      # SECURITY: Per-machine OIDC client secret for Buildbot CI, matching
      # emerald's ci-buildbot-nix/authentik-oidc-secret.
      clan.core.vars.generators.authentik-buildbot-oidc = {
        files.client-secret = {
          owner = "authentik";
          group = "authentik";
          mode = "0400";
        };

        prompts.client-secret = {
          description = "Authentik OIDC client_secret for Buildbot CI";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/client-secret" "$out/client-secret"
        '';
      };

      # SECURITY: Declarative Authentik user passwords (akadmin bootstrap + operator
      # deepwatrcreatur), owned by authentik so runtime blueprint rendering stays private.
      clan.core.vars.generators.authentik-users = {
        files.akadmin-password = {
          owner = "authentik";
          group = "authentik";
          mode = "0400";
        };
        files.deepwatrcreatur-password = {
          owner = "authentik";
          group = "authentik";
          mode = "0400";
        };

        prompts.akadmin-password = {
          description = "Authentik akadmin bootstrap password";
          type = "hidden";
        };
        prompts.deepwatrcreatur-password = {
          description = "Authentik password for deepwatrcreatur";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/akadmin-password" "$out/akadmin-password"
          cp "$prompts/deepwatrcreatur-password" "$out/deepwatrcreatur-password"
        '';
      };

      # INVARIANT: the uid and gid the authentik user already had natively;
      # the containers run as them and own its state and PostgreSQL role.
      users.users.authentik.uid = 995;
      users.groups.authentik.gid = 994;

      services.authentik = {
        enable = true;
        domain = "authentik.deepwatercreature.com";
        bootstrap.passwordFile = userVars.akadmin-password.path;

        # WHY: nixpkgs trails Authentik releases by months, which the identity
        # provider cannot afford (docs/authentik.md). Bump all three together.
        container = {
          enable = true;
          image = "ghcr.io/goauthentik/server:2026.11.1";
          imageFile = pkgs.dockerTools.pullImage {
            imageName = "ghcr.io/goauthentik/server";
            imageDigest = "sha256:14657b22a2a406c7f33bf4884c6bef5ae69ac328fd9e8df183adccd9b28f1c9d";
            hash = "sha256-b//81j2gFm3Qj2yY2E2RtttfQ4DEoa4oeSqycUJN1sg=";
            finalImageName = "ghcr.io/goauthentik/server";
            finalImageTag = "2026.11.1";
          };
          uid = 995;
          gid = 994;
          # UPSTREAM: Authentik refuses to skip a release line, and the
          # database is on 2025.12; drop these once the host runs 2026.11.
          # https://docs.goauthentik.io/install-config/upgrade/
          upgradeSteps =
            let
              step = version: imageDigest: hash: {
                inherit version;
                image = "ghcr.io/goauthentik/server:${version}";
                imageFile = pkgs.dockerTools.pullImage {
                  imageName = "ghcr.io/goauthentik/server";
                  inherit imageDigest hash;
                  finalImageName = "ghcr.io/goauthentik/server";
                  finalImageTag = version;
                };
              };
            in
            [
              (step "2026.2.7" "sha256:da7024c4a7136b2f0fbbae3740c5ed54633edb393b10dc4fae2cdc056b8f70a8" "sha256-y0tic0iXQivGN06UZtsAykWEx9J4dUz5S01y75LV8mw=")
              (step "2026.5.10" "sha256:546bf46065fb95bfdc1f0b2d0f649da063399683c7feb9847c19cb2dee0c388a" "sha256-RpMbAgshfNu8p2Yds2SKY1DdS5sMu89cdogw1mzWGCM=")
              (step "2026.8.7" "sha256:1675a017c46ba7f4f15333aeafeeb64538c581673bcbcd36af872cdf7de4e7f7" "sha256-cKRX/Oq37IiagLVnB0QhzU/xrDc2QsBUXClu0PFfwrg=")
            ];
        };

        applications.oidc = {
          paperless = {
            slug = "paperless-ngx";
            displayName = "Paperless NGX";
            launchUrl = "https://paperless.deepwatercreature.com/";
            clientIdFile = oidcVars.client-id.path;
            clientSecretFile = oidcVars.client-secret.path;
            redirectUris = [
              "https://paperless.deepwatercreature.com/accounts/oidc/authentik/login/callback/"
            ];
          };

          buildbot = {
            slug = "buildbot";
            displayName = "Buildbot CI";
            launchUrl = "https://ci.deepwatercreature.com/";
            clientId = "buildbot";
            clientSecretFile = buildbotOidcVars.client-secret.path;
            redirectUris = [
              "https://ci.deepwatercreature.com/auth/login"
            ];
          };
        };

        # WHY: blueprints.files symlinks into /nix/store, which Authentik rejects
        # (BlueprintRetrievalFailed: Invalid blueprint path). Rendering into
        # /var/lib/authentik/blueprints-rendered writes regular files inside the
        # configured blueprint root.
        blueprints.rendered = {
          proxy-forward-auth = {
            fileName = "proxy-forward-auth.yaml";
            script = ''
              cp ${proxyForwardAuthYaml} "$AUTHENTIK_BLUEPRINT_OUTPUT"
            '';
          };

          users = {
            fileName = "users.yaml";
            script = ''
              export AUTHENTIK_USER_PASSWORD_FILE=${userVars.deepwatrcreatur-password.path}
              ${pkgs.python3}/bin/python - <<'PY'
              import json
              import os
              from pathlib import Path

              password = Path(os.environ["AUTHENTIK_USER_PASSWORD_FILE"]).read_text().strip()
              if not password:
                  raise SystemExit("Authentik deepwatrcreatur password file is empty")

              target = Path(os.environ["AUTHENTIK_BLUEPRINT_OUTPUT"])
              target.write_text(
                  "version: 1\n"
                  "metadata:\n"
                  "  name: Homelab Users\n"
                  "entries:\n"
                  "  - model: authentik_core.user\n"
                  "    identifiers:\n"
                  "      username: deepwatrcreatur\n"
                  "    attrs:\n"
                  "      name: deepwatrcreatur\n"
                  "      email: deepwatrcreatur@gmail.com\n"
                  "      is_active: true\n"
                  f"      password: {json.dumps(password)}\n"
                  "      groups:\n"
                  "        - !Find [authentik_core.group, [name, authentik Admins]]\n"
              )
              PY
            '';
          };
        };
      };

      # Dumped nightly for the borgbackup service (docs/disaster-recovery.md).
      clan.core.postgresql = {
        enable = true;
        databases.authentik = {
          # The Authentik module creates it.
          create.enable = false;
          restore.stopOnRestore = [
            "podman-authentik-worker.service"
            "podman-authentik-server.service"
          ];
        };
      };
      # SECURITY: the dump holds password hashes; Clan writes it world-readable.
      # GOTCHA: pg_restore opens it as postgres, after dropping the database.
      systemd.tmpfiles.rules = [ "d /var/backup 0750 root postgres -" ];
      # INVARIANT: the module generates secrets/secret-key on this host only; a
      # database restored without it loses its sessions and signed tokens.
      clan.core.state.authentik-files = {
        folders = [
          "/var/lib/authentik/secrets"
          "/var/lib/authentik/media"
        ];
        postRestoreScript = "${config.systemd.package}/bin/systemctl restart podman-authentik-server.service podman-authentik-worker.service";
      };

      networking.firewall.allowedTCPPorts = [ 9000 ];
    };
}
