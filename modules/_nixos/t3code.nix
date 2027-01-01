# modules/nixos/t3code.nix
# Dendritic Opt-in NixOS Module for T3 Code (Theo Browne @t3dotgg)
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.desktop.apps.t3code;
  package = pkgs.callPackage ../_packages/t3code.nix { };
in
{
  options.modules.desktop.apps.t3code = {
    enable = lib.mkEnableOption "T3 Code - Agentic AI Coding GUI Harness by Theo Browne (@t3dotgg)";
    openFirewall = lib.mkOption {
      type = lib.types.bool;
      # SECURITY: the daemon runs agents as `user`; Tailscale Serve is the way in.
      default = !cfg.tailscaleServe;
      defaultText = lib.literalExpression "!tailscaleServe";
      description = "Open port 3773 in the firewall, for LAN clients without Tailscale.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      description = "User whose Home Manager T3 Code daemon is configured by this module.";
    };
    tailscaleServe = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Expose the user's T3 Code daemon over Tailscale Serve (HTTPS on :443).
        Makes `user` the Tailscale operator so the unprivileged daemon can manage
        `tailscale serve`. Serve traffic is terminated inside tailscaled, so no
        firewall port needs to be opened for it.
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        home-manager.users.${cfg.user} = {
          imports = [ ../_hm/t3code-daemon.nix ];
          services.t3code.package = package;
        };
        environment.systemPackages = [ package ];
        networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ 3773 ];
      }
      (lib.mkIf cfg.tailscaleServe {
        # SECURITY: any process running as `user` can change what this machine
        # serves (docs/tailnet-boundaries.md#the-tailscale-operator).
        services.tailscale.extraSetFlags = [ "--operator=${cfg.user}" ];
        home-manager.users.${cfg.user}.services.t3code.tailscale = true;
      })
    ]
  );
}
