# Shared flake library functions.
{ config, lib, ... }:
let
  magic = import ./_lib/magic.nix { inherit lib; };
in
{
  flake.lib = {
    diskoLayout = import ./_lib/disko-layout.nix;
    inherit magic;
  };

  perSystem =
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
