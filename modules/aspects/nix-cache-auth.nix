# The reserved Attic push credential. The cache.nix-ci.com substituter and
# its netrc were retired (docs/decisions/0002-self-hosted-ci.md#outcome).
{ config, lib, ... }:
{
  den.aspects.nix-cache-auth.nixos = {
    # WHY: one fleet-wide value, set once with `clan-admin vars set`;
    # sops encrypts a shared var only to machines that declare it.
    clan.core.vars.generators.nix-cache-auth = {
      share = true;
      prompts.attic-token = {
        description = "Attic client JWT for cache-local";
        type = "hidden";
      };
      files.attic-token = { };
      # SECURITY: never put attic-token in a netrc. The attic substituters
      # are plain HTTP and readable anonymously, so Nix would send the
      # push-capable token in clear for no benefit. It is kept for pushes.
      script = ''
        cp "$prompts/attic-token" "$out/attic-token"
      '';
    };
  };

  perSystem =
    { pkgs, ... }:
    let
      invalid = lib.filterAttrs (
        name: host:
        let
          settings = host.config.nix.settings;
          generator = host.config.clan.core.vars.generators.nix-cache-auth or null;
          hostName = host.config.networking.hostName or name;
          inventory = config.homelab.hosts.${hostName} or { };
          isRouter = lib.elem "router" (inventory.roles or [ ]);
        in
        !lib.elem "https://cache.nixos.org" settings.substituters
        || lib.any (lib.hasInfix "nix-ci.com") (settings.substituters ++ (settings.trusted-substituters or [ ]))
        || lib.any (lib.hasPrefix "nix-ci:") settings.trusted-public-keys
        || (generator != null && !(generator.files ? attic-token))
        # SECURITY: routers hold no cache credential (docs/secrets.md#cachebuilder-notes).
        || (isRouter && generator != null)
      ) config.flake.nixosConfigurations;
    in
    {
      checks.nix-cache-auth =
        if invalid == { } then
          pkgs.runCommand "nix-cache-auth" { } "touch $out"
        else
          throw "Inconsistent Nix cache settings on ${lib.concatStringsSep ", " (builtins.attrNames invalid)}";
    };
}
