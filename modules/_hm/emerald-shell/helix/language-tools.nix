# Language servers and formatters for Helix; workstations only.
{ pkgs, ... }:

{
  programs.helix = {
    extraPackages = with pkgs; [
      nil
      nixd
      elixir-ls
      yaml-language-server
      pyright
      black
      typescript-language-server
      prettier
      gopls
      go
    ];
    languages = import ./languages.nix { inherit pkgs; };
  };
}
