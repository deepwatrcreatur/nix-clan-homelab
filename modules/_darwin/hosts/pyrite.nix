# WHY: pyrite is the first Mac to run agents for the Loopyard server on
# emerald. Upstream has no Intel build. Joining it is done by hand once
# (docs/loopyard.md); only the program is declared here.
{ config, pkgs, ... }:
{
  home-manager.users.${config.system.primaryUser}.home.packages = [
    (pkgs.callPackage ../../_packages/loopyard.nix { })
  ];
}
