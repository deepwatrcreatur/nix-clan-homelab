# The rescue system for iPXE: a kernel, and an initrd that carries the whole
# system, so nothing is fetched after boot.
{ modulesPath, ... }:
{
  imports = [
    ./default.nix
    "${modulesPath}/installer/netboot/netboot.nix"
  ];
}
