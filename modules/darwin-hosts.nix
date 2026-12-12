# nix-darwin configurations, one per Intel Mac in inventory/hosts.nix.
# WHY: the Intel hackintoshes share one configuration
# (modules/_darwin/intel-hackintosh.nix), so a new one needs only an
# inventory entry; per-host additions go in modules/_darwin/hosts/<name>.nix.
{ config, inputs, lib, ... }:
let
  intelMacs = lib.filterAttrs (
    _: host: host.kind == "darwin" && host.system == "x86_64-darwin"
  ) config.homelab.hosts;
  hostModule = name: ./_darwin/hosts + "/${name}.nix";
in
{
  flake.darwinConfigurations = lib.mapAttrs (
    name: _:
    inputs.nix-darwin.lib.darwinSystem {
      modules = [
        (import ./_darwin/intel-hackintosh.nix {
          inherit inputs name;
          inherit (config) homelab;
        })
      ]
      ++ lib.optional (builtins.pathExists (hostModule name)) (hostModule name);
    }
  ) intelMacs;
}
