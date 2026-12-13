# Plex HTPC, Plex's 10-foot client for the big screen, next to YouTube TV
# (docs/htpc.md). Used by phoenix and every Intel Mac.
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.plex-htpc;
in
{
  options.programs.plex-htpc = {
    enable = lib.mkEnableOption "Plex HTPC";
    package = lib.mkPackageOption pkgs "plex-htpc" { };
  };

  # GOTCHA: on macOS this option only marks the request; Home Manager cannot
  # install casks, so modules/_darwin/homebrew.nix reads it and adds the
  # plex-htpc cask (nixpkgs' plex-htpc is x86_64-linux only).
  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.packages = [ cfg.package ];
  };
}
