# Spaceman tiling window manager on the Intel Macs (docs/intel-macs.md#spaceman).
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.spaceman;
  rustBin = inputs.rust-overlay.lib.mkRustBin { } pkgs;
  app = "/Applications/Spaceman.app";
  # WHY: bump when the signing below changes, so activation re-signs an
  # unchanged build.
  stamp = "${cfg.package} sign-v2";
  # WHY: the CLI must be the copy inside the signed bundle, as upstream's
  # install links it; a second, unsigned copy from the store would also
  # land in /Applications/Nix Apps.
  cli = pkgs.runCommand "spaceman-cli" { } ''
    mkdir -p $out/bin
    ln -s ${app}/Contents/MacOS/spaceman $out/bin/spaceman
  '';
in
{
  options.programs.spaceman = {
    enable = lib.mkEnableOption "the Spaceman tiling window manager";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../_packages/spaceman.nix {
        rustToolchain = rustBin.stable."1.100.0".minimal;
        src = inputs.spaceman-src;
      };
      description = "Spaceman build whose unsigned Spaceman.app is installed to ${app}.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cli ];

    # WHY: Accessibility (TCC) needs a signed bundle at a stable path, and
    # the build sandbox has no /usr/bin/codesign. Copy and ad-hoc sign it
    # here, only when the build changed: the same build signs to the same
    # code hash, so the Accessibility grant survives switches until the
    # Spaceman version changes.
    # GOTCHA: sign inside out (executables, then bundle); signing the bundle
    # first fails on Intel with "code object is not signed at all"
    # (anomalyco/spaceman#784).
    # GOTCHA: no hardened runtime (--options runtime): its library
    # validation refuses the unsigned Nix libiconv the binaries link, and
    # dyld aborts at launch. Upstream needs it only for notarization.
    system.activationScripts.postActivation.text = lib.mkAfter ''
      spaceman_src=${cfg.package}/Applications/Spaceman.app
      if [ "$(cat '${app}/Contents/Resources/nix-store-path' 2>/dev/null)" != "${stamp}" ]; then
        echo "installing Spaceman ${cfg.package.version} to ${app}..." >&2
        spaceman_tmp=$(mktemp -d /Applications/.spaceman.XXXXXX)
        /usr/bin/ditto "$spaceman_src" "$spaceman_tmp/Spaceman.app"
        chmod -R u+w "$spaceman_tmp/Spaceman.app"
        printf '%s\n' "${stamp}" > "$spaceman_tmp/Spaceman.app/Contents/Resources/nix-store-path"
        for exe in spaceman spaceman-agent; do
          /usr/bin/codesign --force --sign - \
            "$spaceman_tmp/Spaceman.app/Contents/MacOS/$exe"
        done
        /usr/bin/codesign --force --sign - --identifier anomaly.spaceman \
          "$spaceman_tmp/Spaceman.app"
        if /usr/bin/codesign --verify --deep --strict "$spaceman_tmp/Spaceman.app"; then
          rm -rf '${app}'
          mv "$spaceman_tmp/Spaceman.app" '${app}'
        else
          echo "warning: Spaceman failed to sign; keeping the installed copy" >&2
        fi
        rm -rf "$spaceman_tmp"
      fi
    '';
  };
}
