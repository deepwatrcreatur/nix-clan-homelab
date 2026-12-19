# WHY: amethyst runs the standalone Tailscale app from tailscale.com (its own
# system extension and login); nix-darwin's tailscaled beside it would be a
# second, signed-out client competing for the tailnet routes and DNS.
{ lib, ... }:
{
  services.tailscale.enable = lib.mkForce false;
}
