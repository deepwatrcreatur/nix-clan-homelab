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

      # WHY: the Karabiner merge edits a file the Karabiner app also writes;
      # it must keep the user's settings and stay idempotent (docs/htpc.md#remote-control).
      checks.htpc-switch-karabiner =
        let
          home = config.flake.darwinConfigurations.pyrite.config.home-manager.users.deepwatrcreatur;
          rule = pkgs.writeText "rule.json" (builtins.toJSON home.programs.htpc-switch.karabinerRule);
          merge = pkgs.writeShellApplication {
            name = "karabiner-merge-rule";
            runtimeInputs = [ pkgs.jq pkgs.coreutils ];
            text = builtins.readFile ../modules/_hm/workstation-desktop/karabiner-merge-rule.sh;
          };
        in
        pkgs.runCommand "htpc-switch-karabiner" { nativeBuildInputs = [ pkgs.jq pkgs.shellcheck merge ]; } ''
          shellcheck ${../checks/htpc-switch-karabiner-test.sh}
          bash ${../checks/htpc-switch-karabiner-test.sh} ${rule}
          touch $out
        '';
    };
}
