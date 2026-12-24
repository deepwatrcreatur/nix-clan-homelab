{
  config,
  inputs,
  lib,
  ...
}:
{
  den.aspects.router-tunnels.nixos =
    { config, ... }:
    let
      vrrp = config.routerRole.node.mode == "vrrp";
      # WHY: the configured role selects the node holding the identity.
      # Keepalived controls runtime ownership when that node changes state.
      preferred = config.routerRole.full && (!vrrp || config.services.router-ha.role == "master");
      routes = config.services.router-opentunnel.routes;
      publish = preferred && lib.any (route: route.enable) (lib.attrValues routes);
    in
    {
      imports = [ inputs.nix-router-optimized.nixosModules.router-opentunnel ];
      # SECURITY: no enabled routes means no enrollment or public endpoint.
      services.router-opentunnel.enable = publish;
      services.router-ha.masterOnlyUnits = lib.mkIf (vrrp && publish) [ "router-opentunnel.service" ];
    };

  perSystem = { pkgs, ... }: {
    checks.router-opentunnel =
      let
        hosts = config.flake.nixosConfigurations;
        base = hosts.elitedesk;
        empty =
          (base.extendModules {
            modules = [ { services.router-opentunnel.routes = lib.mkForce { }; } ];
          }).config;
        node = base.config.routerRole.node // {
          mode = "vrrp";
        };
        probe.services.router-opentunnel.routes.probe = {
          enable = true;
          port = 9000;
        };
        trial =
          priority:
          (base.extendModules {
            modules = [
              probe
              {
                routerRole.node = node;
                routerRole.vrrpMembers = {
                  elitedesk = node;
                  peer = node // {
                    lanAddress = "10.10.10.2/16";
                    vrrpPriority = priority;
                  };
                };
              }
            ];
          }).config;
        primary = trial 100;
        backup = trial 120;
        standby = (hosts.router-backup.extendModules { modules = [ probe ]; }).config;
        absent = cfg: !(cfg.systemd.services ? router-opentunnel);
      in
      assert absent empty;
      assert absent backup && absent standby;
      assert primary.systemd.services.router-opentunnel.wantedBy == [ ];
      assert lib.elem "router-opentunnel.service" primary.services.router-ha.singleActiveUnits;
      pkgs.runCommand "router-opentunnel-policy" { } "touch $out";
  };
}
