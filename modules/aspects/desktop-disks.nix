{ ... }:
{
  den.aspects.desktop-disks.nixos = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.gnome-disk-utility ];
    services.udisks2.enable = true;
  };
}
