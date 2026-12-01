# WHY: Native Authentik identity provider aspect for authentik-host (nch-sny.17),
# consolidating unified's authentik-native, authentik-paperless-oidc (migrated from
# agenix + runtime Python extractor to direct Clan vars), and authentik-proxy-forward-auth.
{ inputs, ... }:
{
  den.aspects.service-authentik.nixos =
    { config, pkgs, ... }:
    let
      oidcVars = config.clan.core.vars.generators.authentik-paperless-oidc.files;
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

      services.authentik = {
        enable = true;
        domain = "authentik.deepwatercreature.com";
        settings = {
          AUTHENTIK_LISTEN__HTTP = "0.0.0.0:9000";
        };

        applications.oidc.paperless = {
          slug = "paperless-ngx";
          displayName = "Paperless NGX";
          launchUrl = "https://paperless.deepwatercreature.com/";
          clientIdFile = oidcVars.client-id.path;
          clientSecretFile = oidcVars.client-secret.path;
          redirectUris = [
            "https://paperless.deepwatercreature.com/accounts/oidc/authentik/login/callback/"
          ];
        };

        # Declarative Authentik Proxy Providers and Applications for Homelab and Status.
        blueprints.files."proxy-forward-auth.yaml" = ''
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
            - model: authentik_core.application
              identifiers:
                slug: status
              attrs:
                provider: !KeyOf status_provider
                name: Fleet Status (Gatus)
                meta_launch_url: https://status.deepwatercreature.com/
            - model: authentik_outposts.outpost
              identifiers:
                name: authentik Embedded Outpost
              attrs:
                providers:
                  - !KeyOf homelab_provider
                  - !KeyOf status_provider
        '';
      };

      networking.firewall.allowedTCPPorts = [ 9000 ];
    };
}
