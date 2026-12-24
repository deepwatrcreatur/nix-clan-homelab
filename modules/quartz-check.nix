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
        # WHY: quartz runs homeserver's services and answers on its address
        # (nch-sny.76.7).
        assert quartz.services.homebridge.enable && quartz.services.gatus.enable;
        assert lib.elem "${config.homelab.hosts.homeserver.addresses.ip}/16"
          quartz.systemd.network.networks."40-br-lan".address;
        # WHY: br-sync has one port, the onboard I211 (docs/quartz.md). Left to
        # facter's DHCP it would give quartz a second LAN address.
        assert lib.length (lib.filter (n: (n.networkConfig.Bridge or null) == "br-sync") networks) == 1;
        assert quartz.systemd.network.networks."30-sync-port".matchConfig.PermanentMACAddress == "f0:2f:74:cc:be:26";
        # SECURITY: quartz holds no address on the routers' management network.
        assert (quartz.systemd.network.networks."40-br-sync".address or [ ]) == [ ];
        assert quartz.systemd.network.networks."30-spare-port".linkConfig.Unmanaged;
        assert lib.hasInfix ''iifname "br-sync" accept'' quartz.networking.firewall.extraReversePathFilterRules;
        # WHY: the attic-cache substituter is a short name.
        assert quartz.systemd.network.networks."40-br-lan".dhcpV4Config.UseDomains == true;
        assert !(builtins.elem "router" (config.homelab.hosts.quartz.roles or [ ]));
        # WHY: the operator works on quartz over SSH and expects the shared
        # operator profile there, not the minimal user-server one, but without
        # the workstations' development extras.
        assert quartz.home-manager.users.deepwatrcreatur.programs.nix-index-database.comma.enable;
        assert lib.any (p: lib.getName p == "fastfetch") quartz.home-manager.users.deepwatrcreatur.home.packages;
        assert !(lib.any (p: lib.elem (lib.getName p) [ "ansible-core" "meld" ]) quartz.home-manager.users.deepwatrcreatur.home.packages);
        # WHY: these aliases call commands only workstations have.
        assert !(quartz.home-manager.users.deepwatrcreatur.programs.fish.shellAliases ? update);
        assert quartz.programs.mtr.enable && lib.elem pkgs.perf quartz.environment.systemPackages;
        # WHY: first-boot HM activations race Nix's CA schema migration (nch-sny.101).
        assert lib.all (h: h.systemd.services.home-manager-root.serviceConfig.Restart == "on-failure"
          && h.systemd.services.home-manager-deepwatrcreatur.serviceConfig.Restart == "on-failure"
          && h.systemd.services.home-manager-root.environment.NIX_REMOTE == "daemon"
          && h.systemd.services.home-manager-deepwatrcreatur.environment.NIX_REMOTE == "daemon") [ quartz routerBackup ];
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
