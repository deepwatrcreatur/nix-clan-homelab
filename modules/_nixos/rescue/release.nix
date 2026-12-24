# One publishable version of the rescue images: netboot files and ISOs of every
# edition, with a SHA-256 manifest over all of them.
{
  lib,
  runCommand,
  # { <edition> = { netboot = <nixos config>; iso = <nixos config>; }; }
  editions,
}:
let
  tops = lib.concatMapStrings (e: "${e.netboot.system.build.toplevel}") (lib.attrValues editions);
  nixosVersion = (lib.head (lib.attrValues editions)).netboot.system.nixos.version;
  # The hash tells apart two images built from the same nixpkgs.
  version = "${nixosVersion}-${builtins.substring 0 8 (builtins.hashString "sha256" (builtins.unsafeDiscardStringContext tops))}";
in
runCommand "rescue-release-${version}" { passthru = { inherit version; }; } (
  ''
    mkdir -p $out/iso
    echo ${version} > $out/version
  ''
  + lib.concatStrings (
    lib.mapAttrsToList (name: e: ''
      mkdir $out/${name}
      ln -s ${e.netboot.system.build.kernel}/${e.netboot.system.boot.loader.kernelFile} $out/${name}/bzImage
      ln -s ${e.netboot.system.build.netbootRamdisk}/initrd $out/${name}/initrd
      ln -s ${e.netboot.system.build.netbootIpxeScript}/netboot.ipxe $out/${name}/netboot.ipxe
      ln -s ${e.iso.system.build.isoImage}/iso/*.iso $out/iso/
    '') editions
  )
  + ''
    cd $out
    find -L . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS
  ''
)
