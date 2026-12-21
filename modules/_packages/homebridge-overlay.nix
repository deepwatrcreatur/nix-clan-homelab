# WHY: nixos-26.05 ships Homebridge 2.0.2 and its UI 5.22.0, and the UI's own
# update button cannot replace store paths. Pin newer releases here; drop
# this overlay once the nixpkgs release carries these versions or newer.
# UPSTREAM: pkgs/by-name/ho/homebridge{,-config-ui-x}/package.nix in nixpkgs;
# keep the attributes below in step with those recipes.
/**
  Overlay that pins Homebridge and homebridge-config-ui-x newer than nixpkgs.

  # Inputs

  `final`
  : the package set after all overlays (fetchers, autoPatchelfHook)

  `prev`
  : the package set before this overlay (the recipes being overridden)
*/
final: prev: {
  homebridge = prev.homebridge.overrideAttrs (_: rec {
    version = "2.6.0";
    src = final.fetchFromGitHub {
      owner = "homebridge";
      repo = "homebridge";
      tag = "v${version}";
      hash = "sha256-8ZGXV0h2vGFzOQi5v1RlrWWbZhG8iZgZpNJSYSO2xEc=";
    };
    npmDeps = final.fetchNpmDeps {
      name = "homebridge-${version}-npm-deps";
      inherit src;
      hash = "sha256-V/XtBU+rxy4eBPHATZ3aOPx7WZd/S13NG5GD3tTqVMg=";
    };
  });

  homebridge-config-ui-x = prev.homebridge-config-ui-x.overrideAttrs (old: rec {
    version = "5.31.0";
    src = final.fetchFromGitHub {
      owner = "homebridge";
      repo = "homebridge-config-ui-x";
      tag = "v${version}";
      hash = "sha256-2Wbi9uyrwolYBTynWR773nADWjHe0UjC1caktJw3S3I=";
    };
    npmDeps = final.fetchNpmDeps {
      name = "homebridge-config-ui-x-${version}-npm-deps";
      inherit src;
      hash = "sha256-9CQz332P/q8kzovkEZ6n/n9EX8K9fcdUaLjmnqGFDPA=";
    };
    npmDeps_ui = final.fetchNpmDeps {
      name = "homebridge-config-ui-x-${version}-npm-deps-ui";
      src = "${src}/ui";
      hash = "sha256-Ut5b7hJD2TkXlu/sUknQlfAJ80wN6O7ytR0Pip7t38c=";
    };
    # WHY: 5.3x builds its UI with sass-embedded, which spawns a prebuilt Dart
    # binary linked for an FHS loader; patch it after the UI's npm install.
    # UPSTREAM: same fix as nixos-unstable's recipe (5.30.2).
    preBuild = old.preBuild + ''
      for dir in ui/node_modules/sass-embedded-linux-{x64,arm64}/dart-sass; do
        if [ -d "$dir" ]; then autoPatchelf "$dir"; fi
      done
    '';
    npmInstallFlags = [ "--ignore-scripts" ];
    nativeBuildInputs = old.nativeBuildInputs ++ [ final.autoPatchelfHook ];
    # WHY: autoPatchelf runs only on sass-embedded above; leave the installed
    # output (prebuilt node-pty and the like) untouched.
    dontAutoPatchelf = true;
  });
}
