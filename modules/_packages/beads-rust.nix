{ fetchurl, lib, stdenvNoCC }:
let
  version = "0.7.6";
  # WHY: upstream ships static release binaries; build-from-source would pull
  # a Rust toolchain that Intel macs only get by compiling it themselves.
  sources = {
    x86_64-linux = {
      asset = "linux_musl_amd64";
      hash = "sha256-KLifjyZUCkyeYkKzyfyTvN2J9OwLnJeSiVAoxT9b8r0=";
    };
    x86_64-darwin = {
      asset = "darwin_amd64";
      hash = "sha256-dzKlv6lU9Vm/CCKtoHHzJBa4pG4yrTOBnAfVlCspxG4=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "beads-rust: no release binary for ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "beads-rust";
  inherit version;

  src = fetchurl {
    url = "https://github.com/Dicklesworthstone/beads_rust/releases/download/v${version}/br-${version}-${source.asset}.tar.gz";
    inherit (source) hash;
  };

  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    tar -xzf "$src" br
    install -Dm755 br "$out/bin/beads-rust"
    runHook postInstall
  '';

  meta = {
    description = "Beads issue tracker";
    license = lib.licenses.mit;
    mainProgram = "beads-rust";
    platforms = builtins.attrNames sources;
  };
}
