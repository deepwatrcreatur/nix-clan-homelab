{ config, ... }:
let
  printerAddress = config.homelab.hosts.phoenix-hp-m477.addresses.ip;
in
{
  den.aspects.hardware-printer-phoenix-m477.nixos =
    { ... }:
    {
      imports = [
        ../_nixos/hp-print-scan.nix
        (import ../_nixos/printers/phoenix-hp-m477.nix { inherit printerAddress; })
      ];
    };
}
