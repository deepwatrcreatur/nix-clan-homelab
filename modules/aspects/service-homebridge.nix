# WHY: Homebridge HomeKit bridge aspect for homeserver (nch-sny.16).
{ ... }:
{
  den.aspects.service-homebridge.nixos =
    { pkgs, ... }:
    {
      # WHY: newer Homebridge and UI than nixos-26.05 ships.
      nixpkgs.overlays = [ (import ../_packages/homebridge-overlay.nix) ];

      services.homebridge = {
        enable = true;
        openFirewall = true;

        settings = {
          bridge = {
            name = "Homelab Homebridge";
            username = "0E:10:11:69:00:01";
            pin = "173-29-451";
          };
        };

        uiSettings.port = 8581;
      };

      # Open firewall for Govee Child Bridge
      networking.firewall.allowedTCPPorts = [ 42140 ];

      # Native build dependencies for plugins (SwitchBot, Bluetooth)
      systemd.services.homebridge.path = [
        pkgs.openssl
        pkgs.python3
        pkgs.gcc
        pkgs.gnumake
      ];

      # homebridge-alexa requires unauthenticated accessory access; UI sudo manages plugins
      systemd.services.homebridge.environment = {
        UIX_INSECURE_MODE = "1";
        HOMEBRIDGE_CONFIG_UI_SUDO = "1";
      };
    };
}
