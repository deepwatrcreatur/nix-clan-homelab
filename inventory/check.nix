# WHY: keeps nix-clan-homelab's inventory aligned with unified during migration.
# INVARIANT: transitional guardrail only — delete this file and
# checks.inventory-matches-unified once zero active hosts have status == "unified"
# (see docs/unified-retirement.md for full burn-down and retirement criteria).
{
  lib,
  pkgs,
  hosts,
  domain,
  networks,
  unified,
}:
let
  legacyInventory = import (unified + "/lib/hosts.nix");
  # WHY: the pinned Unified inventory predates the Kea doorbell DNS rename.
  doorbellNames = {
    "418" = "418doorbell";
    "420" = "420doorbell";
  };
  legacyNetwork = lib.mapAttrs' (
    name: host: lib.nameValuePair (doorbellNames.${name} or name) host
  ) legacyInventory.hosts;
  legacyComposition = lib.filterAttrs (_: host: !(host.archived or false)) (
    (import (unified + "/den/inventory/hosts.nix")) // (import (unified + "/den/inventory/darwin.nix"))
  );
  legacyBuilder = import (unified + "/lib/remote-builder.nix") { };

  active = lib.filterAttrs (name: host: !(host.archived || name == "clan-spike")) hosts;
  # WHY: macminim4 was gifted away and archived here ahead of unified's retirement (nch-sny.23).
  retiredHere = [ "macminim4" ];
  legacyNames = builtins.filter (n: !(builtins.elem n retiredHere)) (
    lib.unique (builtins.attrNames legacyNetwork ++ builtins.attrNames legacyComposition)
  );
  withRole = role: lib.filterAttrs (_: host: builtins.elem role host.roles);
  # WHY: once unified retires a migrated NixOS host's system definition (lattitude,
  # unified #257), only its network entry is left to compare. Non-NixOS hosts
  # (proxmox nodes) are not in legacyComposition and remain in legacyBuilder.nonNixosHosts.
  composedInUnified = lib.filterAttrs (
    name: host: !host.migrated || host.kind != "nixos" || legacyComposition ? ${name}
  );
  builderClients = composedInUnified (withRole "remoteBuilderClient" hosts);
  cacheServers = withRole "cacheServer" hosts;
  derivedMetadataMatches = lib.concatLists (lib.mapAttrsToList (
    name: host:
    lib.optional (
      host.inventoryName != name
      || host.fqdn != "${name}.${domain}"
      || host.sshHostKeyAlias != host.fqdn
      || host.deployBackend != (if builtins.elem "router" host.roles then "deploy-rs" else "clan")
      || host.deployTarget != (if host.router != null && host.router.mode == "vrrp" then builtins.head (lib.splitString "/" host.router.lanAddress) else host.sshTarget)
    ) "Derived host metadata differs for ${name}"
  ) hosts);

  sort = lib.sort builtins.lessThan;
  sameNames = actual: expected: sort actual == sort expected;

  networkMatches = lib.mapAttrsToList (
    name: legacy:
    let
      host = hosts.${name} or null;
    in
    lib.optional (
      host == null
      ||
        host.addresses != {
          ip = legacy.ip or null;
          hostname = legacy.hostname or null;
          sshHostname = legacy.sshHostname or null;
        }
      || host.sshUser != (legacy.sshUser or "deepwatrcreatur")
      || host.aliases != (legacy.aliases or [ ])
      || host.description != (legacy.description or "")
      || host.includeSsh != (legacy.includeSsh or true)
      || host.dhcpReservation != (legacy.dhcpReservation or null)
      || (if host.router == null then [ ] else host.router.ddnsServices) != (legacy.ddnsServices or [ ])
    ) "Network inventory differs for ${name}"
  ) legacyNetwork;

  compositionMatches = lib.mapAttrsToList (
    name: legacy:
    let
      host = hosts.${name} or null;
    in
    lib.optional (
      host == null
      || host.kind != legacy.kind
      || host.system != legacy.system
      || host.sshUser != (legacy.username or (legacyNetwork.${name}.sshUser or "deepwatrcreatur"))
    ) "System inventory differs for ${name}"
  ) legacyComposition;

  errors =
    lib.optional (!sameNames (builtins.attrNames active) legacyNames) "Active host names differ"
    ++ derivedMetadataMatches
    ++ lib.optional (networks != legacyInventory.networks) "Network topology differs"
    ++ lib.concatLists networkMatches
    ++ lib.concatLists compositionMatches
    ++ lib.optional (
      !sameNames (builtins.attrNames (
        lib.filterAttrs (_: host: host.kind == "nixos") builderClients
      )) legacyBuilder.nixosHosts
    ) "NixOS builder clients differ"
    ++ lib.optional (
      !sameNames (builtins.attrNames (
        lib.filterAttrs (_: host: host.kind != "nixos") builderClients
      )) legacyBuilder.nonNixosHosts
    ) "Non-NixOS builder clients differ"
    ++ lib.optional (
      !sameNames (lib.concatLists (
        lib.mapAttrsToList (name: host: [ name ] ++ host.cacheAliases) cacheServers
      )) legacyBuilder.cacheHosts
    ) "Cache servers differ"
    ++ lib.optional (
      !(lib.all (host: lib.all (alias: builtins.elem alias host.aliases) host.cacheAliases) (
        builtins.attrValues cacheServers
      ))
    ) "Legacy cache names must be host aliases"
    ++ lib.optional (
      !sameNames (builtins.attrNames (withRole "router" active)) (
        builtins.attrNames (
          lib.filterAttrs (_: host: builtins.elem "router-router" (host.aspectsList or [ ])) legacyComposition
        )
      )
    ) "Router-class hosts differ"
    ++ lib.optional (
      !sameNames (builtins.attrNames (composedInUnified (withRole "desktop" active))) (
        builtins.attrNames (lib.filterAttrs (_: host: host.isDesktop or false) legacyComposition)
      )
    ) "Desktops differ";
in
assert lib.assertMsg (errors == [ ]) (lib.concatStringsSep "\n" errors);
pkgs.runCommand "inventory-matches-unified" { } "touch $out"
