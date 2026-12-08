# WHY: attic-init runs on the cache host early in boot, before LAN DNS can
# resolve attic-cache; its attic client must use loopback or the first start
# fails and raises a failed-unit notification (docs/emerald-migration.md).
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      init = config.flake.nixosConfigurations.emerald.config.systemd.services.attic-init;
      # WHY: builtins.match drops string context; re-add it so the dir is in the sandbox.
      configHome = lib.addContextFrom init.script (lib.head (builtins.match ''.*export XDG_CONFIG_HOME="([^"]+)".*'' init.script));
    in
    {
      checks.attic-init-loopback = pkgs.runCommand "attic-init-loopback" { } ''
        cfg=${configHome}/attic/config.toml
        grep -Eq '^endpoint = "http://(127\.0\.0\.1|localhost|\[::1\]):5001/?"$' "$cfg" || {
          echo "attic-init endpoint is not loopback:"; cat "$cfg"; exit 1
        }
        touch $out
      '';
    };
}
