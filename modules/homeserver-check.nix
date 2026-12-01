# WHY: Validate the homeserver Clan candidate (nch-sny.16) evaluates with LXC core,
# systemd-networkd DHCP, and all 9 homeserver services + Clan var generators.
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.homeserver.config;
      generators = host.clan.core.vars.generators;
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
        assert host.services.homepage-dashboard.enable;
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
