{
  lib,
  stdenv,
  fetchurl,
}:

stdenv.mkDerivation rec {
  pname = "iventoy-free";
  version = "1.0.53";

  src = fetchurl {
    url = "https://github.com/ventoy/PXE/releases/download/v${version}/iventoy-${version}-linux-x86_64-free.tar.gz";
    hash = "sha256-4bfI1xEWztLs4ydp0I4sERdMomYFbJnlwnRiK/T0f2g=";
  };

  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/iventoy"
    cp -a . "$out/share/iventoy"

    runHook postInstall
  '';

  meta = {
    description = "iVentoy Free Edition PXE server";
    homepage = "https://www.iventoy.com/";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
  };
}
