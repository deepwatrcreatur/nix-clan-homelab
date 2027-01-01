# WHY: one Loopyard server coordinates agents on every machine; the others
# only run its runner (docs/loopyard.md).
{ ... }:
let
  port = 4040;
in
{
  den.aspects.loopyard-server = {
    nixos =
      { lib, ... }:
      {
        users.users.deepwatrcreatur.linger = lib.mkDefault true;
        # SECURITY: whoever signs in can run commands as deepwatrcreatur, so
        # reach it over the tailnet only; the LAN stays closed. In order: the
        # page, its plain-HTTP certificate help, and the two runner links.
        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
          port
          (port + 1)
          (port + 2)
          (port + 3)
        ];
      };

    provides.deepwatrcreatur.homeManager = {
      imports = [ ../_hm/loopyard-server.nix ];
      services.loopyard-server = {
        enable = true;
        inherit port;
        # GOTCHA: do not put Tailscale Serve or Caddy on loopback in front
        # instead. Loopyard trusts loopback requests that name localhost.
        bind = "0.0.0.0";
      };
    };
  };
}
