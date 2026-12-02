# WHY: Validate the authentik-host Clan candidate (nch-sny.17) evaluates with LXC core,
# systemd-networkd DHCP, native Authentik, forward-auth blueprints, and Paperless OIDC
# credentials wired directly through Clan vars.
{ config, ... }:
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
        pkgs.runCommand "authentik-host-candidate" { } "touch $out";
    };
}
