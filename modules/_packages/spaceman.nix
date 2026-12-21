# Spaceman (anomalyco/spaceman) built from source for x86_64-darwin, where
# upstream publishes no binaries. Produces the CLI in bin/ and an unsigned
# Spaceman.app; modules/_darwin/spaceman.nix signs and installs the bundle
# during activation, since the build sandbox has no /usr/bin/codesign.
{
  lib,
  makeRustPlatform,
  rustToolchain,
  src,
}:
let
  rustPlatform = makeRustPlatform {
    cargo = rustToolchain;
    rustc = rustToolchain;
  };
  cargoToml = lib.importTOML "${src}/Cargo.toml";
in
rustPlatform.buildRustPackage {
  pname = "spaceman";
  version = cargoToml.package.version or cargoToml.workspace.package.version;
  inherit src;

  cargoHash = "sha256-mB/L+gmFINE9xxnlSBc3PBb/xC/Ee9WX87RVKTZyDrg=";
  cargoBuildFlags = [ "--workspace" "--bins" ];
  # GOTCHA: rune-text include_bytes! its fonts from "../../../rune/assets",
  # a sibling crate in the rune git repo. Vendoring names that crate
  # rune-<version>, so give it its repo name back.
  postPatch = ''
    git_src=$(dirname "$(echo "$cargoDepsCopy"/source-git-*/rune-text-*)")
    chmod u+w "$git_src"
    ln -s "$(basename "$(echo "$git_src"/rune-[0-9]*)")" "$git_src/rune"
    echo "spaceman: linked $git_src/rune -> $(readlink "$git_src/rune")"
  '';
  # WHY: the tests drive live windows and Accessibility; they cannot run in
  # the build sandbox.
  doCheck = false;

  postInstall = ''
    app=$out/Applications/Spaceman.app
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp $out/bin/spaceman-agent $out/bin/spaceman "$app/Contents/MacOS/"
    cp app/Info.plist "$app/Contents/Info.plist"
    rm $out/bin/spaceman-agent
  '';

  meta = {
    description = "Native macOS tiling window manager built around stable logical windows";
    homepage = "https://github.com/anomalyco/spaceman";
    license = lib.licenses.mit;
    mainProgram = "spaceman";
    platforms = [ "x86_64-darwin" "aarch64-darwin" ];
  };
}
