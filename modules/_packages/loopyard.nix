# Loopyard (https://github.com/loopyard/loopyard): one server that runs coding
# agents on several machines. Upstream publishes Apple silicon builds only, so
# build its own one-file package from source for NixOS and the Intel Macs.
{
  beam29Packages,
  esbuild,
  fetchFromGitHub,
  fetchurl,
  lib,
  linkFarm,
  stdenv,
  tailwindcss_3,
}:
let
  inherit (stdenv.hostPlatform) system isDarwin;
  beamPackages = beam29Packages.extend (_: prev: { elixir = prev.elixir_1_20; });
  pname = "loopyard";
  # WHY: the newest tag (v2.0.0-dev.95) is 950 commits behind; pin the commit
  # that was tried on emerald and pyrite.
  version = "2.0.0-dev-unstable-2026-12-31";
  src = fetchFromGitHub {
    owner = "loopyard";
    repo = "loopyard";
    rev = "bf6c85f1e15a2dd0ecef79ac81afbb420c7ac053";
    hash = "sha256-y1Ba/1XvfPLK4ebHJbVf/12Gik+qGwqGN6ff0iVupEk=";
  };

  targets = {
    x86_64-linux = {
      triple = "x86_64-unknown-linux-gnu";
      program = "loopyard-linux-x86_64";
      lumis = "sha256:5d05a540db22ce18fc5e06fa54c0a82dbc91824fae5f9faf8ac92888bdee90fa";
      mdex = "sha256:e15fe913045b23b4bf5d1253435c091ba24624a7d5268254742b79db8a76eefc";
    };
    x86_64-darwin = {
      triple = "x86_64-apple-darwin";
      program = "loopyard-macos-x86_64";
      lumis = "sha256:5782f07c43270630fe1f07df65a0a741d3338f59f0ade2fbf48a27cdf9225659";
      mdex = "sha256:900c00f7221eb6cb58824a9d134f1cf4529494fa3532a14c680b16997bf418ce";
    };
  };
  target = targets.${system} or (throw "loopyard: no build for ${system}");

  # WHY: two dependencies fetch a compiled library while they compile. The
  # hashes are the ones those packages publish in their checksum files, and
  # the dependency checks them again.
  nif = url: name: hash: {
    inherit name;
    path = fetchurl {
      url = "${url}/${name}";
      inherit hash;
    };
  };
  precompiled = linkFarm "loopyard-precompiled-nifs" [
    (nif "https://github.com/leandrocp/lumis/releases/download/hex-lumis/v0.10.15"
      "liblumis_nif-v0.10.15-nif-2.15-${target.triple}.so.tar.gz"
      target.lumis
    )
    (nif "https://github.com/leandrocp/mdex_native/releases/download/v0.5.1"
      "libmdex_native_nif-v0.5.1-nif-2.15-${target.triple}.so.tar.gz"
      target.mdex
    )
  ];
in
beamPackages.mixRelease {
  inherit pname version src;
  mixFodDeps = beamPackages.fetchMixDeps {
    pname = "${pname}-deps";
    inherit version src;
    # WHY: fixup writes Linux or Mac store paths into scripts; without it one
    # hash holds for both.
    dontFixup = true;
    hash = "sha256-4wfq2iAbwieZSb9ejfz7TodGWFSZEvIJ+gQciWc++rg=";
  };

  env = {
    RUSTLER_PRECOMPILED_GLOBAL_CACHE_PATH = precompiled;
  };

  # UPSTREAM: http://localhost hung, because the port was reserved on [::1]
  # with a listener that never answers. Drop when fixed there.
  patches = [ ./loopyard-port-lock.patch ];

  postPatch = ''
    cat >> config/config.exs <<'CONFIG'
    config :tailwind, path: "${lib.getExe tailwindcss_3}", version_check: false
    config :esbuild, path: "${lib.getExe esbuild}", version_check: false
    CONFIG
  '';

  # The steps of upstream's `mix package`, without fetching anything.
  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    ${lib.optionalString isDarwin ''
      # WHY: packing signs with options nixpkgs' codesign stand-in lacks.
      mkdir -p "$TMPDIR/apple"
      ln -s /usr/bin/codesign "$TMPDIR/apple/codesign"
      export PATH="$TMPDIR/apple:$PATH"
    ''}
    mix do deps.loadpaths --no-deps-check + compile --no-deps-check
    mix do deps.loadpaths --no-deps-check + assets.deploy
    mix do deps.loadpaths --no-deps-check + release --no-deps-check --overwrite
    runHook postBuild
  '';

  doCheck = true;
  # Upstream's own check of the packed file: it unpacks, starts and answers.
  checkPhase = ''
    runHook preCheck
    elixir rel/check_runner.exs "dist/${target.program}" "_build/prod/rel/loopyard/bin/loopyard"
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 "dist/${target.program}" "$out/bin/loopyard"

    # WHY: the program is compressed inside that file, where Nix cannot see
    # the libraries it links to, so garbage collection would break it. List
    # them in plain text to keep them. Build tools are only named in build
    # notes, and the release carries its own Erlang (the full one is 1 GB);
    # checks.loopyard runs the server without them.
    mkdir -p "$out/nix-support"
    grep -rhaoE '${builtins.storeDir}/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+' "_build/prod/rel/loopyard" \
      | grep -vE -- '-(erlang|esbuild|tailwindcss_3|loopyard)-[0-9]' \
      | sort -u > "$out/nix-support/loopyard-runtime-references"
    runHook postInstall
  '';

  # GOTCHA: stripping, wrapping or patching the file breaks the packed copy
  # (and the signature on a Mac).
  dontFixup = true;

  meta = {
    description = "Run coding agents on your machines from one page";
    homepage = "https://github.com/loopyard/loopyard";
    license = lib.licenses.agpl3Only;
    mainProgram = "loopyard";
    platforms = builtins.attrNames targets;
  };
}
