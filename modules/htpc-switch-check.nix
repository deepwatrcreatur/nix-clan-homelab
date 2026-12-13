{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      # WHY: the macOS hotkey is Lua that only runs on the Macs; exercise the
      # generated config against a stub Hammerspoon here (docs/htpc.md#switching).
      checks.htpc-switch-hammerspoon =
        let
          home = config.flake.darwinConfigurations.pyrite.config.home-manager.users.deepwatrcreatur;
          initLua = pkgs.writeText "init.lua" home.xdg.configFile."hammerspoon/init.lua".text;
        in
        pkgs.runCommand "htpc-switch-hammerspoon" { nativeBuildInputs = [ pkgs.lua ]; } ''
          luac -p ${initLua}
          lua ${../checks/htpc-switch-hammerspoon-test.lua} ${initLua}
          touch $out
        '';
    };
}
