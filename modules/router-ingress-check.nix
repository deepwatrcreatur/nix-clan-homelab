# Which names the primary router serves to the internet (nch-sny.120). Anything
# else must be LAN/overlay only, through `restricted` or `authenticated` in
# _nixos/router-primary-edge.nix.
{ config, lib, ... }:
let
  inherit (config.homelab) domain;
  # Each of these has its own login, which is the only guard from outside.
  public = {
    ${domain} = "redirect only";
    "www.${domain}" = "redirect only";
    "authentik.${domain}" = "the login itself; remote sign-in needs it";
    "home-assistant.${domain}" = "phone app and the Alexa skill; Home Assistant login";
    "nightscout.${domain}" = "phone app and uploaders; AUTH_DEFAULT_ROLES is denied";
    "paperless.${domain}" = "documents away from home; Paperless login or Authentik";
    "scrypted.${domain}" = "cameras away from home; Scrypted login";
  };
  refusal = ''respond "Access restricted to home LAN and Tailnet" 403'';
  vhosts = config.flake.nixosConfigurations.elitedesk.config.services.caddy.virtualHosts;
  # Plain HTTP on the gateway's LAN address serves PXE images.
  open = lib.filterAttrs (
    name: vhost: !lib.hasPrefix "http://" name && !lib.hasInfix refusal vhost.extraConfig
  ) vhosts;
  nightscout =
    config.flake.nixosConfigurations.podman.config.virtualisation.oci-containers.containers.nightscout;
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.router-ingress =
        let
          unlisted = lib.subtractLists (builtins.attrNames public) (builtins.attrNames open);
          stale = lib.subtractLists (builtins.attrNames open) (builtins.attrNames public);
        in
        assert lib.assertMsg (unlisted == [ ]) "open to the internet but not listed: ${toString unlisted}";
        assert lib.assertMsg (stale == [ ]) "listed as public but not open: ${toString stale}";
        assert nightscout.environment.AUTH_DEFAULT_ROLES == "denied";
        pkgs.runCommand "router-ingress" { } "touch $out";
    };
}
