# Desktop for the rescue image: the fleet's Sway session with a browser, a disk
# viewer and a file manager that opens network shares.
{ pkgs, ... }:
{
  imports = [ ../sway-session.nix ];

  environment.systemPackages = with pkgs; [
    firefox
    gnome-disk-utility
    # INVARIANT: no thunar-volman or udiskie: they would mount disks by
    # themselves (./default.nix).
    thunar
    adwaita-icon-theme
  ];
  services.udisks2.enable = true;
  # smb://, sftp:// and dav:// in Thunar.
  services.gvfs.enable = true;
  # WHY: no account has a password to type into a polkit prompt; wheel already
  # has passwordless sudo.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (subject.isInGroup("wheel")) return polkit.Result.YES;
    });
  '';

  hardware.graphics.enable32Bit = false;
  # WHY: the target's GPU may have no working driver; draw in software then.
  environment.sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";

  environment.etc = {
    # Read after sway's stock configuration (Super+Enter terminal, Super+d menu).
    "sway/config.d/rescue.conf".text = ''
      bar bar-0 mode invisible
      exec waybar
    '';
    "xdg/waybar/config".text = builtins.toJSON {
      height = 32;
      modules-left = [
        "custom/terminal"
        "custom/files"
        "custom/disks"
        "custom/browser"
        "sway/workspaces"
      ];
      modules-right = [
        "network"
        "memory"
        "clock"
      ];
      "custom/terminal" = {
        format = " Terminal ";
        on-click = "foot";
      };
      "custom/files" = {
        format = " Files ";
        on-click = "thunar";
      };
      "custom/disks" = {
        format = " Disks ";
        on-click = "gnome-disks";
      };
      "custom/browser" = {
        format = " Browser ";
        on-click = "firefox";
      };
      network.format = "{ifname} {ipaddr} ";
      memory.format = "RAM {percentage}% ";
    };
  };
}
