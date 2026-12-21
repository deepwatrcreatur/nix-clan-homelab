# WHY: homeserver's services (nch-sny.16) now run on quartz (nch-sny.76.7):
# check that all of them, their Clan var generators and firewall ports are
# there. The LXC-only assertions left with the homeserver LXC.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.quartz.config;
      generators = host.clan.core.vars.generators;
      # nch-uqn: switches with a managementUrl form the Networking section.
      networking = lib.findFirst (s: s ? Networking) null host.services.homepage-dashboard.services;
      infrastructure =
        lib.findFirst (s: s ? "Status & Infrastructure") null
          host.services.homepage-dashboard.services;
    in
    {
      checks.homeserver-services =
        assert host.systemd.network.enable;
        assert host.services.homebridge.enable;
        # WHY: the overlay in _packages/homebridge-overlay.nix must reach the
        # service; nixos-26.05 alone ships 2.0.2 / 5.22.0.
        assert lib.versionAtLeast config.flake.nixosConfigurations.quartz.pkgs.homebridge.version "2.6.0";
        assert lib.versionAtLeast config.flake.nixosConfigurations.quartz.pkgs.homebridge-config-ui-x.version "5.31.0";
        assert host.services.semaphore.enable;
        assert host.services.roundtable.enable;
        assert host.services.gatus.enable;
        assert !host.systemd.services.gatus.serviceConfig.DynamicUser;
        assert lib.all (n: lib.any (e: e.name == n) host.services.gatus.settings.endpoints) [
          "attic-cache"
          "attic-observatory"
        ];
        assert host.services.homepage-dashboard.enable;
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
        pkgs.runCommand "homeserver-services" { } "touch $out";
    };
}
