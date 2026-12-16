# WHY: Superlogical Rex server on NixOS workstations (phoenix, emerald) using
# upstream's official NixOS and Home Manager modules (decision 0003).
# The login server exposes deepwatrcreatur's personal Rex server over the host's
# existing Tailscale Serve on HTTPS :7297 (avoiding :443, where t3code serves),
# while Home Manager keeps the personal user server alive across deploys
# (X-SwitchMethod = "keep-old") and installs terminfo plus the SSH TERM guard.
{ inputs, ... }:
{
  den.aspects.rex = {
    nixos =
      { lib, ... }:
      {
        imports = [
          inputs.rex.nixosModules.default
        ];

        # WHY: rex login-server keeps no logind session open for the account
        # server; without lingering, systemd stops the user server shortly after
        # a remote request finishes, killing every terminal inside it.
        users.users.deepwatrcreatur.linger = lib.mkDefault true;

        services.rex.loginServer = {
          enable = lib.mkDefault true;
          tailscaleServe = {
            enable = lib.mkDefault true;
            # WHY: 7297 avoids colliding with t3code's Tailscale Serve on :443;
            # Rex clients automatically probe both 443 and 7297 by hostname.
            httpsPort = lib.mkDefault 7297;
          };
          # SECURITY: admits authenticated members of this private tailnet to
          # deepwatrcreatur's account; narrow to "tailscale:<login>" if the
          # tailnet is ever shared with other people.
          accounts.deepwatrcreatur.principals = lib.mkDefault [ "tailscale:*" ];
          defaults."tailscale:*" = lib.mkDefault "deepwatrcreatur";
        };
      };

    provides.deepwatrcreatur.homeManager =
      { lib, ... }:
      {
        imports = [
          inputs.rex.homeManagerModules.default
        ];

        programs.rex.enable = lib.mkDefault true;
        services.rex.enable = lib.mkDefault true;
      };
  };
}
