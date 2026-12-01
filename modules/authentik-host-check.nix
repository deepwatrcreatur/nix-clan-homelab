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
      paperless = host.services.authentik.applications.oidc.paperless;
    in
    {
      checks.authentik-host-candidate =
        assert !host.zramSwap.enable;
        assert !host.nix.settings.sandbox;
        assert host.systemd.network.enable;
        assert host.services.authentik.enable;
        assert host.services.authentik.domain == "authentik.deepwatercreature.com";
        assert builtins.elem 9000 host.networking.firewall.allowedTCPPorts;
        assert paperless.clientIdFile == oidcVars.client-id.path;
        assert paperless.clientSecretFile == oidcVars.client-secret.path;
        assert host.services.authentik.blueprints.files ? "proxy-forward-auth.yaml";
        pkgs.runCommand "authentik-host-candidate" { } "touch $out";
    };
}
