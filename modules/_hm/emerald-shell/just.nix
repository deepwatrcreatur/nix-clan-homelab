{ lib, pkgs, ... }:
let
  # WHY: here rather than in tool-aliases.nix, so hosts without these commands
  # do not get aliases to them.
  aliases = {
    j = "just-home";
    update = "update-system";
    nh-update = "nh-update-system";
  };
  justHome = pkgs.writeShellScriptBin "just-home" ''
    exec ${pkgs.just}/bin/just --justfile "$HOME/.justfile" --working-directory . "$@"
  '';
  recipeCommand =
    name: recipe:
    pkgs.writeShellApplication {
      inherit name;
      text = ''
        flags=()
        while (( $# )); do
          case "$1" in
            --) shift; break ;;
            -*) flags+=("$1"); shift ;;
            *) break ;;
          esac
        done
        exec ${justHome}/bin/just-home "''${flags[@]}" ${recipe} "$@"
      '';
    };
in
{
  programs = {
    bash.shellAliases = aliases;
    zsh.shellAliases = aliases;
    fish.shellAliases = aliases;
    nushell.shellAliases = lib.mapAttrs (_: command: "^${command}") aliases;
  };

  home.file.".justfile".source = ./Justfile;
  home.packages = [
    pkgs.just
    justHome
    (recipeCommand "update-system" "update")
    (recipeCommand "nh-update-system" "nh-update")
  ];
}
