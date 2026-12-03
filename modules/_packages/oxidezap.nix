{
  appimageTools,
  fetchurl,
  lib,
}:

let
  pname = "oxidezap";
  version = "0-unstable-2026-11-26";
  desktopId = "org.oxidezap.client.local";
  # WHY: the nightly tag moves. Fetch the asset for 429db1a by ID and verify its published hash.
  src = fetchurl {
    name = "${pname}-${version}-x86_64.AppImage";
    url = "https://api.github.com/repos/oxidezap/client/releases/assets/797177768";
    curlOptsList = [ "--header" "Accept: application/octet-stream" ];
    hash = "sha256-izNXs+AvnY1WpClu70wgRvyvi8X7JcxmqVInS3gLYqs=";
  };
  appimageContents = appimageTools.extractType2 { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${appimageContents}/usr/share/applications/${desktopId}.desktop \
      "$out/share/applications/${desktopId}.desktop"
    cp -r ${appimageContents}/usr/share/icons "$out/share/"
  '';

  meta = {
    description = "Unofficial WhatsApp desktop client";
    homepage = "https://github.com/oxidezap/client";
    license = lib.licenses.mit;
    mainProgram = pname;
    platforms = [ "x86_64-linux" ];
  };
}
