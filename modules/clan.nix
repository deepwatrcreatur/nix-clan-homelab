# Clan owns machine lifecycle (install, vars, deploy). Host composition comes
# from den: each clan machine imports its den host's mainModule.
# GOTCHA: only den.hosts.x86_64-linux is mapped; add other systems here when
# a non-x86 machine joins. The Intel Macs join from modules/darwin-hosts.nix.
{
  inputs,
  config,
  lib,
  ...
}:
let
  # WHY: den outputs with their own destination are evaluation fixtures.
  denHosts = lib.filterAttrs (_: host: host.intoAttr == [ ]) (config.den.hosts.x86_64-linux or { });
  # INVARIANT: matches router.monitoring.grafanaDataDir in router-role.nix
  # (asserted by checks.borgbackup-restore).
  grafanaLiveDb = "/var/log/router/grafana/data/grafana.db";
in
{
  imports = [ inputs.clan-core.flakeModules.default ];

  flake.clan = {
    meta.name = "deepwater";
    # WHY: the LAN zone Technitium serves and Kea registers hosts in; SSH host
    # certificates are issued for <machine>.<domain>.
    meta.domain = config.homelab.domain;

    inventory.machines = lib.mapAttrs (
      name: _:
      let
        host = config.homelab.hosts.${name};
      in
      {
        tags = host.roles;
        # WHY: host certificates name <machine>.<domain>; the alias checks them
        # even when the deploy target is an address (a router's LAN IP has no
        # DNS record). Omit targetHost for bootstrap outputs without a deploy target.
        deploy = lib.optionalAttrs (host.deployTarget != null) {
          targetHost = "${host.sshUser}@${host.deployTarget}?HostKeyAlias=${host.sshHostKeyAlias}";
        };
      }
    ) denHosts;

    # Persistent host keys, CA-signed host certificates, root access for the
    # operator keys; every machine also trusts the CA as a client.
    inventory.instances.sshd = {
      roles.server.tags.all = { };
      roles.server.settings.authorizedKeys = {
        deepwatrcreatur = lib.fileContents ../keys/deepwatrcreatur-phoenix.pub;
        deepwatrcreatur-stable = lib.fileContents ../keys/deepwatrcreatur-stable.pub;
        deepwatrcreatur-pyrite = lib.fileContents ../keys/deepwatrcreatur-pyrite.pub;
        deepwatrcreatur-amethyst = lib.fileContents ../keys/deepwatrcreatur-amethyst.pub;
      };
      roles.client.tags.all = { };
    };

    # Automated encrypted backups via clan-core's borgbackup clanService (nch-a9a.1).
    # WHY: emerald hosts the LAN Borg repos via roles.server so clan-core wires
    # the borg user, /var/lib/borgbackup/<client>, and restricted authorized_keys
    # automatically for every client machine.
    inventory.instances.borgbackup =
      let
        backupClients = lib.filterAttrs (
          name: _: builtins.elem "backup" (config.homelab.hosts.${name}.roles or [ ])
        ) denHosts;
      in
      {
        module = {
          name = "borgbackup";
          input = "clan-core";
        };
        # WHY: router-role backs up a SQLite snapshot (grafana.db.backup); the
        # live file changes mid-run and makes borg exit 1 (nch-yeb).
        roles.client.machines = lib.mapAttrs (
          name: _:
          lib.optionalAttrs (config.homelab.hosts.${name}.router != null) {
            settings.exclude = [ grafanaLiveDb ];
          }
        ) backupClients;
        roles.server.machines.emerald = {
          settings.address = "emerald.${config.homelab.domain}";
        };
      };

    # INVARIANT: fleet hosts reserve nixosConfigurations for Clan by setting
    # intoAttr = [ ] (modules/den.nix).
    # den adds hostPlatform only when it instantiates the host itself.
    machines = lib.mapAttrs (_: host: {
      imports = [ host.mainModule ];
      nixpkgs.hostPlatform = lib.mkDefault host.system;
      # WHY: clan otherwise encrypts only to the admin running the command;
      # the admins group (sops/groups/admins) holds both operator keys.
      clan.core.sops.defaultGroups = [ "admins" ];
    }) denHosts;
  };

  perSystem =
    { config, inputs', pkgs, ... }:
    {
      devShells.default = pkgs.mkShell {
        packages = [
          config.packages.fleet-deploy
          config.packages.fleet-status
          config.packages.flake-update
          config.packages.beads-q
          inputs'.clan-core.packages.clan-cli
          # SECURITY: the sops admin identity is the operator SSH key, converted
          # per invocation; no age key file is ever written. docs/plan.md#nch-sny3
          (pkgs.writeShellApplication {
            name = "clan-admin";
            runtimeInputs = [
              inputs'.clan-core.packages.clan-cli
              pkgs.ssh-to-age
            ];
            text = ''
              SOPS_AGE_KEY="$(ssh-to-age -private-key -i "''${CLAN_ADMIN_SSH_KEY:-$HOME/.ssh/id_ed25519}")"
              export SOPS_AGE_KEY
              exec clan "$@"
            '';
          })
        ];
      };
    };
}
