# WHY: Validate the homeserver Clan candidate (nch-sny.16) evaluates with LXC core,
# systemd-networkd DHCP, and all 9 homeserver services + Clan var generators.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.homeserver.config;
      generators = host.clan.core.vars.generators;
      # nch-uqn: switches with a managementUrl form the Networking section.
      networking = lib.findFirst (s: s ? Networking) null host.services.homepage-dashboard.services;
      infrastructure =
        lib.findFirst (s: s ? "Status & Infrastructure") null
          host.services.homepage-dashboard.services;
    in
    {
      checks.homeserver-candidate =
        assert !host.zramSwap.enable;
        assert !host.nix.settings.sandbox;
        assert host.systemd.network.enable;
        assert host.services.homebridge.enable;
        assert host.services.semaphore.enable;
        assert host.services.roundtable.enable;
        assert host.services.gatus.enable;
        assert !host.systemd.services.gatus.serviceConfig.DynamicUser;
        assert lib.all (n: lib.any (e: e.name == n) host.services.gatus.settings.endpoints) [
          "attic-cache"
          "attic-observatory"
        ];
        assert host.services.homepage-dashboard.enable;
        # nch-f46h: homepage status dots need unprivileged ping inside the LXC,
        # within the container's mapped gid range.
        assert host.boot.kernel.sysctl."net.ipv4.ping_group_range" == "0 65535";
        assert lib.any (
          e:
          (e."Attic Observatory".href or null)
          == "http://attic-cache.${config.homelab.domain}:8082"
        ) infrastructure."Status & Infrastructure";
        assert networking != null && builtins.length networking.Networking == 7;
        assert lib.any (e: e ? "YuanLey YS100-0008MS (8x 10G SFP+, managed)") networking.Networking;
        assert host.systemd.services ? hbbs;
        assert host.systemd.services ? hbbr;
        assert host.systemd.services ? aruba-instant-on-exporter;
        assert generators ? aruba-instant-on-credentials;
        assert generators ? roundtable-secrets;
        assert builtins.elem 9590 host.networking.firewall.allowedTCPPorts;
        assert builtins.elem 21115 host.networking.firewall.allowedTCPPorts;
        pkgs.runCommand "homeserver-candidate" { } "touch $out";
    };
}
