# nix-darwin machines, one per Intel Mac in inventory/hosts.nix.
# WHY: the Intel hackintoshes share one configuration
# (modules/_darwin/intel-hackintosh.nix), so a new one needs only an
# inventory entry; per-host additions go in modules/_darwin/hosts/<name>.nix.
# Each is a clan machine (machineClass "darwin"): clan builds
# darwinConfigurations.<name> from this flake's nix-darwin input, deploys it
# with `clan machines update` (darwin-rebuild on the Mac itself) and
# delivers its vars.
{ config, inputs, lib, ... }:
let
  intelMacs = lib.filterAttrs (
    _: host: host.kind == "darwin" && host.system == "x86_64-darwin"
  ) config.homelab.hosts;
  hostModule = name: ./_darwin/hosts + "/${name}.nix";
in
{
  flake.clan.inventory.machines = lib.mapAttrs (_: host: {
    machineClass = "darwin";
    tags = host.roles;
    # WHY: same certificate-free pin as the known_hosts entry
    # (modules/_hm/emerald-shell/ssh.nix): macOS keeps its own host key.
    deploy.targetHost = "${host.sshUser}@${host.deployTarget}?HostKeyAlias=${host.sshHostKeyAlias}";
  }) intelMacs;

  flake.clan.machines = lib.mapAttrs (
    name: host: {
      imports = [
        (import ./_darwin/intel-hackintosh.nix {
          inherit inputs name;
          inherit (config) homelab;
        })
      ]
      # GOTCHA: a Mac joins the vars only once `migrated`: its first
      # `clan-admin vars generate <name>` creates the machine key the shared
      # secrets are encrypted to (docs/intel-macs.md).
      ++ lib.optionals host.migrated [
        ./_nixos/workstation-user-secrets.nix
        (
          { config, lib, ... }:
          {
            # GOTCHA: sops-nix installs secrets with mkAfter in postActivation,
            # after Home Manager's activation in the same script, so a first
            # switch seeded fnox from files that did not exist yet. Install
            # them before Home Manager too (the later run is a no-op).
            system.activationScripts.postActivation.text = lib.mkBefore ''
              ${config.launchd.daemons.sops-install-secrets.command}
            '';
          }
        )
      ]
      ++ lib.optional (builtins.pathExists (hostModule name)) (hostModule name);
      # WHY: as for the NixOS machines (modules/clan.nix): encrypt to both
      # operator keys, not only the admin running the command.
      clan.core.sops.defaultGroups = [ "admins" ];
    }
  ) intelMacs;
}
