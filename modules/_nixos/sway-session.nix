# Sway session with greetd autologin, without Home Manager. Shared by the
# desktop-sway aspect and the graphical rescue image (rescue/graphical.nix).
{ lib, pkgs, ... }:
{
  programs.sway = {
    enable = true;
    wrapperFeatures.gtk = true;
    extraPackages = with pkgs; [
      swaylock
      swayidle
      foot
      wmenu
      fuzzel
      waybar
      wl-clipboard
      mako
      i3status
      brightnessctl
      playerctl
      pavucontrol
    ];
  };

  # Hardware graphics & video acceleration (Mesa radeonsi VA-API / OpenGL)
  hardware.graphics = {
    enable = lib.mkDefault true;
    enable32Bit = lib.mkDefault true;
  };

  # Audio via PipeWire
  services.pipewire = {
    enable = lib.mkDefault true;
    pulse.enable = lib.mkDefault true;
  };

  # Polkit authentication agent
  security.polkit.enable = true;

  # XDG Desktop Portals for Wayland (wlr + gtk)
  xdg.portal = {
    enable = true;
    wlr.enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-wlr
      pkgs.xdg-desktop-portal-gtk
    ];
    config.common.default = [
      "wlr"
      "gtk"
    ];
  };

  # Greetd login manager: auto-login into sway session
  services.greetd = {
    enable = true;
    settings = {
      initial_session = {
        command = "${pkgs.sway}/bin/sway";
        user = "deepwatrcreatur";
      };
      default_session = {
        command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --remember-session --cmd ${pkgs.sway}/bin/sway";
        user = "greeter";
      };
    };
  };

  users.users.deepwatrcreatur = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "video"
      "render"
      "input"
      "audio"
    ];
  };

  users.users.greeter = {
    isSystemUser = true;
    group = "greeter";
    extraGroups = [
      "video"
      "input"
    ];
  };
  users.groups.greeter = { };

  # Prevent conflicts with other display managers
  services.displayManager.gdm.enable = lib.mkDefault false;
  services.displayManager.sddm.enable = lib.mkDefault false;
  services.xserver.displayManager.lightdm.enable = lib.mkDefault false;
}
