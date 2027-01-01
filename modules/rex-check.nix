# WHY: verifies the upstream Superlogical Rex NixOS login-server and Home
# Manager user-server wiring on phoenix and emerald without colliding with
# t3code's Tailscale Serve port (443).
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.rex =
        let
          hosts = [ "phoenix" "emerald" ];
          operator = "tailscale:deepwatrcreatur@gmail.com";
          checkHost =
            name:
            let
              cfg = config.flake.nixosConfigurations.${name}.config;
              home = cfg.home-manager.users.deepwatrcreatur;
            in
            cfg.services.rex.loginServer.enable
            && !cfg.services.rex.enable
            && cfg.services.rex.loginServer.tailscaleServe.enable
            && cfg.services.rex.loginServer.tailscaleServe.httpsPort == 7297
            && cfg.services.rex.loginServer.accounts.deepwatrcreatur.principals == [ operator ]
            && cfg.services.rex.loginServer.defaults == { ${operator} = "deepwatrcreatur"; }
            # t3code is reached through Tailscale Serve, not the LAN.
            && !(lib.elem 3773 cfg.networking.firewall.allowedTCPPorts)
            && cfg.users.users.deepwatrcreatur.linger
            && cfg.systemd.services ? rex-login-server
            && cfg.systemd.services ? rex-tailscale-serve
            && home.programs.rex.enable
            && home.services.rex.enable
            && home.systemd.user.services ? rex
            && home.systemd.user.services.rex.Unit.X-SwitchMethod == "keep-old";
        in
        assert lib.all checkHost hosts;
        pkgs.runCommand "rex-check" { } "touch $out";
    };
}
