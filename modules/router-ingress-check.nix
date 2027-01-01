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
  # Names with one open route; the rest of the name is restricted. The open part
  # is spelled out, so widening it fails this check.
  partial."ci.${domain}" = [
    # GitHub's webhook, signed with a secret that Buildbot verifies.
    "@githubWebhook {"
    "method POST"
    "path /change_hook/github"
    "}"
    "handle @githubWebhook {"
    "reverse_proxy ${config.homelab.hosts.emerald.addresses.ip}:80"
    "}"
  ];
  refusal = ''respond "Access restricted to home LAN and Tailnet" 403'';
  vhosts = config.flake.nixosConfigurations.elitedesk.config.services.caddy.virtualHosts;
  linesOf =
    vhost:
    builtins.filter (line: line != "") (map lib.trim (lib.splitString "\n" vhost.extraConfig));
  # The lines after the `tls` block and before the first @trusted matcher.
  openPart =
    vhost:
    let
      body = lib.drop (lib.lists.findFirstIndex (line: line == "}") 0 (linesOf vhost) + 1) (linesOf vhost);
    in
    lib.take (lib.lists.findFirstIndex (lib.hasPrefix "@trusted") (builtins.length body) body) body;
  # Private: refuses by default, and every route in it is for @trusted clients.
  private =
    vhost:
    openPart vhost == [ ]
    && lib.elem refusal (linesOf vhost)
    && lib.all (line: lib.hasPrefix "@trusted" line || lib.hasPrefix "handle @trusted" line || line == "handle {") (
      builtins.filter (line: lib.hasPrefix "@" line || lib.hasPrefix "handle" line) (linesOf vhost)
    );
  # Plain HTTP on the gateway's LAN address serves PXE images.
  open = lib.filterAttrs (name: vhost: !lib.hasPrefix "http://" name && !private vhost) vhosts;
  known = builtins.attrNames (public // partial);
  nightscout =
    config.flake.nixosConfigurations.podman.config.virtualisation.oci-containers.containers.nightscout;
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.router-ingress =
        let
          unlisted = lib.subtractLists known (builtins.attrNames open);
          stale = lib.subtractLists (builtins.attrNames open) known;
        in
        assert lib.assertMsg (unlisted == [ ]) "open to the internet but not listed: ${toString unlisted}";
        assert lib.assertMsg (stale == [ ]) "listed as public but not open: ${toString stale}";
        assert lib.all (
          name:
          lib.assertMsg (
            openPart vhosts.${name} == partial.${name} && lib.elem refusal (linesOf vhosts.${name})
          ) "${name}: its open route changed: ${toString (openPart vhosts.${name})}"
        ) (builtins.attrNames partial);
        assert nightscout.environment.AUTH_DEFAULT_ROLES == "denied";
        pkgs.runCommand "router-ingress" { } "touch $out";
    };
}
