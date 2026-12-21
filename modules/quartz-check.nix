# WHY: quartz hosts router-backup as an Incus VM (docs/decisions/0008-quartz-router-vm.md).
# The VM's NIC MACs pin its interface names, the host must never configure
# the passed-through WAN port, and the VM holds only router credentials.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      quartz = config.flake.nixosConfigurations.quartz.config;
      routerBackup = config.flake.nixosConfigurations.router-backup.config;
      homeserver = config.flake.nixosConfigurations.homeserver.config;
      devices = config.homelab.hosts.router-backup.router.devices;
      profile = lib.findFirst (p: p.name == "router-backup") null quartz.virtualisation.incus.preseed.profiles;
      networks = lib.attrValues quartz.systemd.network.networks;
      matchesWan =
        n: (n.matchConfig.PermanentMACAddress or null) == devices.wan.mac || (n.matchConfig.MACAddress or null) == devices.wan.mac;
      wanNetworks = lib.filter matchesWan networks;
      # SECURITY: credentials docs/plan.md#routers keeps off routers.
      forbidden = [
        "nix-cache-auth"
        "nix-remote-builder"
        "root-ssh-identity"
        "roundtable-secrets"
        "aruba-instant-on-credentials"
      ];
    in
    {
      checks.quartz-router-backup =
        assert quartz.virtualisation.incus.enable;
        # INVARIANT: until nch-sny.76.7 moves their state, Homebridge (same
        # HomeKit bridge ID) and Gatus (alerts) run only on the homeserver LXC.
        assert !quartz.services.homebridge.enable && homeserver.services.homebridge.enable;
        assert !quartz.services.gatus.enable && homeserver.services.gatus.enable;
        # WHY: the attic-cache substituter is a short name.
        assert quartz.systemd.network.networks."40-br-lan".dhcpV4Config.UseDomains == true;
        assert !(builtins.elem "router" (config.homelab.hosts.quartz.roles or [ ]));
        assert profile != null;
        assert profile.devices.lan.hwaddr == devices.lan.mac;
        assert profile.devices.management.hwaddr == devices.management.mac;
        assert profile.devices.wan.type == "pci";
        assert builtins.length wanNetworks == 1;
        assert (builtins.head wanNetworks).linkConfig.Unmanaged;
        assert lib.all (g: !(routerBackup.clan.core.vars.generators ? ${g})) forbidden;
        assert routerBackup.nix.buildMachines == [ ];
        # WHY: Homepage rejects requests to an address missing from allowedHosts.
        assert lib.hasInfix "${config.homelab.hosts.quartz.addresses.ip}:8082" quartz.services.homepage-dashboard.allowedHosts;
        pkgs.runCommand "quartz-router-backup" { } "touch $out";
    };
}
