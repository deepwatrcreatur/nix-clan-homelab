{ inputs }:
{ pkgs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
in
{
  home.packages = with pkgs; [
    ansible
    bun
    cloc
    flow-control
    grex
    jnv
    navi
    sad
    xdg-ninja
    yamllint
    (callPackage ./spinnyfetch.nix { })
    inputs.leaf.packages.${system}.default
    inputs.nix-markit.packages.${system}.markit
  ];
}
