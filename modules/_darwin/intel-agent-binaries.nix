# WHY: llm-agents packages these from per-platform upstream binaries but has
# no x86_64-darwin entries; upstream does publish Intel builds. Versions are
# pinned here (not read from llm-agents) so a bump there cannot pair a new
# version with these hashes. Refresh with nix-prefetch-url when updating.
{ lib, stdenvNoCC, fetchurl, unzip, makeWrapper, ripgrep }:
let
  single =
    { pname, version, url, hash, bin, description, homepage, license }:
    stdenvNoCC.mkDerivation {
      inherit pname version;
      src = fetchurl { inherit url hash; };
      dontUnpack = true;
      dontStrip = true;
      installPhase = ''
        runHook preInstall
        install -Dm755 $src $out/bin/${bin}
        runHook postInstall
      '';
      meta = {
        inherit description homepage license;
        mainProgram = bin;
        platforms = [ "x86_64-darwin" ];
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      };
    };
in
{
  amp = single rec {
    pname = "amp";
    version = "0.0.1796616041-g6c715d";
    url = "https://static.ampcode.com/cli/${version}/amp-darwin-x64";
    hash = "sha256-3WGcUhVzMwZ+jBIIKdFSf9Dn/vhANiwIDYrSZct9/ww=";
    bin = "amp";
    description = "Sourcegraph Amp coding agent CLI";
    homepage = "https://ampcode.com";
    license = lib.licenses.unfree;
  };

  forgecode = single rec {
    pname = "forgecode";
    version = "2.14.0";
    url = "https://github.com/tailcallhq/forgecode/releases/download/v${version}/forge-x86_64-apple-darwin";
    hash = "sha256-tCsqvGk2sRPoxguMROPA5Wc/2Xw9fM7r0fuLgwlxSf4=";
    bin = "forge";
    description = "Forge AI pair programmer";
    homepage = "https://forgecode.dev";
    license = lib.licenses.asl20;
  };

  workmux = stdenvNoCC.mkDerivation rec {
    pname = "workmux";
    version = "0.1.286";
    src = fetchurl {
      url = "https://github.com/raine/workmux/releases/download/v${version}/workmux-darwin-amd64.tar.gz";
      hash = "sha256-7rIHmDAbWGwBA2BaSqoHxDf63IDBHTrM1GWGFu76/YQ=";
    };
    sourceRoot = ".";
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 workmux $out/bin/workmux
      runHook postInstall
    '';
    meta = {
      description = "Git worktrees and tmux windows for parallel agent work";
      homepage = "https://github.com/raine/workmux";
      license = lib.licenses.mit;
      mainProgram = "workmux";
      platforms = [ "x86_64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  kilocode-cli = stdenvNoCC.mkDerivation rec {
    pname = "kilocode-cli";
    version = "7.8.40";
    src = fetchurl {
      url = "https://registry.npmjs.org/@kilocode/cli-darwin-x64/-/cli-darwin-x64-${version}.tgz";
      hash = "sha256-Meqg43bXZHHFD/XY+KLuLx4wr+3TX9Z5XgsrlvHg/yk=";
    };
    sourceRoot = "package";
    dontBuild = true;
    dontStrip = true;
    # GOTCHA: kilo resolves tree-sitter and console assets next to itself,
    # so the whole bin/ directory moves together.
    installPhase = ''
      runHook preInstall
      mkdir -p $out/libexec/kilocode $out/bin
      cp -r bin/. $out/libexec/kilocode/
      ln -s $out/libexec/kilocode/kilo $out/bin/kilocode
      runHook postInstall
    '';
    meta = {
      description = "Kilo Code CLI coding agent";
      homepage = "https://kilocode.ai/cli";
      license = lib.licenses.asl20;
      mainProgram = "kilocode";
      platforms = [ "x86_64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # WHY: the binary anomalyco/tap's opencode-v2 formula installs. Homebrew
  # has to build its ripgrep dependency from source on Intel, and that
  # failed in Homebrew's patch step; ripgrep comes from nixpkgs here.
  opencode = stdenvNoCC.mkDerivation rec {
    pname = "opencode";
    version = "2.5.1";
    src = fetchurl {
      url = "https://opencode.ai/files/bin/${version}/opencode-darwin-x64-baseline.zip";
      hash = "sha256-cinH0iIzE2DdZH7IrbFYhmpT9+6JGN/s/xLnLxyktDc=";
    };
    nativeBuildInputs = [ unzip makeWrapper ];
    sourceRoot = ".";
    # GOTCHA: a bun-compiled binary; stripping drops the embedded app.
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 opencode $out/libexec/opencode/opencode
      makeWrapper $out/libexec/opencode/opencode $out/bin/opencode \
        --suffix PATH : ${lib.makeBinPath [ ripgrep ]}
      runHook postInstall
    '';
    meta = {
      description = "AI coding agent for the terminal";
      homepage = "https://opencode.ai";
      license = lib.licenses.mit;
      mainProgram = "opencode";
      platforms = [ "x86_64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # WHY: from the darwin_amd64 manifest that antigravity's install.sh reads.
  antigravity-cli = stdenvNoCC.mkDerivation rec {
    pname = "antigravity-cli";
    version = "1.5.28";
    src = fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${version}-5974023193100288/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-bqGJFOG4YkCnXTaRPio/nXt5FETFNf94UaPsUMYL3HYj2EQFZZa4FE4QAH2xFidGvFKdK2jVDc9QsrkvQqCGlA==";
    };
    sourceRoot = ".";
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 antigravity $out/bin/agy
      runHook postInstall
    '';
    meta = {
      description = "CLI for Google Antigravity, an agentic development platform";
      homepage = "https://antigravity.google";
      license = lib.licenses.unfree;
      mainProgram = "agy";
      platforms = [ "x86_64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # WHY: nixpkgs 26.05's zig build of flow-control fails on x86_64-darwin.
  flow-control = stdenvNoCC.mkDerivation rec {
    pname = "flow-control";
    version = "0.7.2";
    src = fetchurl {
      url = "https://github.com/neurocyte/flow/releases/download/v${version}/flow-v${version}-macos-x86_64.tar.gz";
      hash = "sha256-22volYTvQRSLCly0QCOfBhN8HJ5xq1igPokJmb6q9aM=";
    };
    sourceRoot = ".";
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 flow $out/bin/flow
      runHook postInstall
    '';
    meta = {
      description = "Programmer's text editor";
      homepage = "https://github.com/neurocyte/flow";
      license = lib.licenses.mit;
      mainProgram = "flow";
      platforms = [ "x86_64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
}
