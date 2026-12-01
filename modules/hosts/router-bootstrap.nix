# WHY: Minimal bootstrap NixOS output for first-stage router-class VM installs.
{ den, ... }:
{
  den.aspects.router-bootstrap = {
    includes = with den.aspects; [
      nixos-base
      bootstrap-base
      console-password
      remote-builder-client
    ];

    nixos = {
      system.stateVersion = "25.11";
      time.timeZone = "America/Toronto";
    };
  };
}
