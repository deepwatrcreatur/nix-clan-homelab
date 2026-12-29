# Shared flake library functions.
{ config, lib, ... }:
let
  magic = import ./_lib/magic.nix { inherit lib; };
in
{
  # Declared so that several modules can add functions.
  options.flake.lib = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = { };
    description = "Functions shared by this flake's modules and commands.";
  };

  config.flake.lib = {
    diskoLayout = import ./_lib/disko-layout.nix;
    inherit magic;
  };

  config.perSystem =
    { pkgs, ... }:
    {
      checks.magic-network-derivation =
        let
          mac = magic.mac "elitedesk-lan";
          ula = magic.ula "homelab-lan";
          secondChar = builtins.substring 1 1 mac;
        in
        assert builtins.elem secondChar [ "2" "6" "a" "e" ];
        assert builtins.stringLength mac == 17;
        assert builtins.substring 0 2 ula == "fd";
        assert builtins.stringLength ula == 14;
        pkgs.runCommand "magic-network-derivation" { } "touch $out";
    };
}
