# WHY: KDE Plasma 6 desktop session with SDDM autologin, KWallet PAM integration,
# graphics/audio defaults and base KDE packages (docs/emerald-migration.md#part-2).
{ den, ... }:
{
  den.aspects.desktop-plasma.includes = [ den.aspects.desktop-disks ];
  den.aspects.desktop-plasma.nixos =
    { lib, pkgs, ... }:
    let
      plasmaBasePackages = with pkgs; [
        kdePackages.plasma-desktop
        kdePackages.systemsettings
        kdePackages.plasma-systemmonitor
        kdePackages.kate
        kdePackages.dolphin
        kdePackages.konsole
        dconf-editor
        aha
        libsecret
      ];

      plasmaFonts = with pkgs; [
        noto-fonts
        noto-fonts-color-emoji
        fira-code
        fira-code-symbols
      ];
    in
    {
      services.desktopManager.plasma6.enable = true;
      services.displayManager.sddm.enable = true;

      services.displayManager = {
        defaultSession = lib.mkDefault "plasma";
        autoLogin = {
          enable = lib.mkDefault true;
          user = lib.mkDefault "deepwatrcreatur";
        };
      };

      # KWallet PAM integration so SDDM autologin unlocks kwallet
      security.pam.services = {
        sddm.kwallet = {
          enable = true;
          package = pkgs.kdePackages.kwallet-pam;
        };
        sddm-autologin.kwallet = {
          enable = true;
          package = pkgs.kdePackages.kwallet-pam;
        };
      };

      hardware.graphics.enable = lib.mkDefault true;
      services.pipewire = {
        enable = lib.mkDefault true;
        pulse.enable = lib.mkDefault true;
      };
      security.polkit.enable = true;
      programs.dconf.enable = true;

      environment.systemPackages = plasmaBasePackages;

      xdg.portal = {
        enable = true;
        extraPortals = [
          pkgs.xdg-desktop-portal-gtk
          pkgs.kdePackages.xdg-desktop-portal-kde
        ];
      };

      fonts = {
        packages = plasmaFonts;
        fontconfig.defaultFonts = {
          monospace = [ "Fira Code" ];
          sansSerif = [ "Noto Sans" ];
          serif = [ "Noto Serif" ];
          emoji = [ "Noto Color Emoji" ];
        };
      };
    };
}
