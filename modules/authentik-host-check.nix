# WHY: Validate the authentik-host Clan candidate (nch-sny.17) evaluates with LXC core,
# systemd-networkd DHCP, Authentik in the official container, forward-auth blueprints, and Paperless OIDC
# credentials wired directly through Clan vars.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.authentik-host.config;
      oidcVars = host.clan.core.vars.generators.authentik-paperless-oidc.files;
      buildbotOidcVars = host.clan.core.vars.generators.authentik-buildbot-oidc.files;
      userVars = host.clan.core.vars.generators.authentik-users.files;
      paperless = host.services.authentik.applications.oidc.paperless;
      buildbot = host.services.authentik.applications.oidc.buildbot;
      proxyScript = pkgs.writeText "proxy-script" host.services.authentik.blueprints.rendered.proxy-forward-auth.script;
    in
    {
      checks.authentik-host-candidate =
        assert !host.zramSwap.enable;
        assert !host.nix.settings.sandbox;
        assert host.systemd.network.enable;
        assert host.services.authentik.enable;
        assert host.services.authentik.domain == "authentik.deepwatercreature.com";
        assert host.services.authentik.bootstrap.passwordFile == userVars.akadmin-password.path;
        assert builtins.elem 9000 host.networking.firewall.allowedTCPPorts;
        assert paperless.clientIdFile == oidcVars.client-id.path;
        assert paperless.clientSecretFile == oidcVars.client-secret.path;
        assert buildbot.slug == "buildbot";
        assert buildbot.clientId == "buildbot";
        assert buildbot.clientSecretFile == buildbotOidcVars.client-secret.path;
        assert host.services.authentik.blueprints.rendered ? proxy-forward-auth;
        assert host.services.authentik.blueprints.rendered ? users;
        # WHY: docs/authentik.md; the tag, digest-pinned archive and uid move together.
        assert host.services.authentik.container.enable;
        assert lib.hasSuffix ":${host.services.authentik.container.imageFile.imageTag}" host.services.authentik.container.image;
        assert host.users.users.authentik.uid == host.services.authentik.container.uid;
        assert !(host.services.redis.servers.authentik.enable or false);
        pkgs.runCommand "authentik-host-candidate" { } ''
          # nch-k9hf: both dashboard proxies keep sessions longer than an open
          # tab's polling, or its status checks hit the login redirect.
          yaml=$(cat ${proxyScript} | grep -o '/nix/store/[^ ]*proxy-forward-auth.yaml')
          test "$(grep -c 'access_token_validity: days=7' "$yaml")" -eq 2
          # iVentoy's unauthenticated web UI is reachable only through this app.
          grep -q 'slug: iventoy' "$yaml"
          grep -q -- '- !KeyOf iventoy_provider' "$yaml"
          touch $out
        '';
    };
}
