# The rescue system as a UEFI ISO for a USB stick.
{
  config,
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    ./default.nix
    "${modulesPath}/installer/cd-dvd/iso-image.nix"
  ];

  isoImage = {
    makeEfiBootable = true;
    makeUsbBootable = true;
    edition = lib.mkDefault "rescue";
    # The default adds the architecture and passes ISO 9660's 32 characters.
    volumeID = "nixos-${config.isoImage.edition}-${config.system.nixos.release}";
  };
  image.baseName = lib.mkForce "nixos-${config.isoImage.edition}-${config.system.nixos.release}-x86_64-linux";
  # WHY: the USB stick can be pulled and the target's disks stay free.
  boot.kernelParams = [ "copytoram" ];
}
