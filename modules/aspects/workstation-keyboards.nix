{
  den.aspects.workstation-keyboards.nixos =
    { pkgs, ... }:
    {
      hardware.keyboard.qmk.enable = true;
      environment.systemPackages = with pkgs; [
        qmk
        vial
      ];
      # WHY: VIA and Vial's bundled rules make every hidraw device writable by all users.
      services.udev.packages = [
        (pkgs.writeTextDir "lib/udev/rules.d/70-workstation-via.rules" (
          builtins.readFile ../_nixos/70-workstation-via.rules
        ))
      ];
    };
}
