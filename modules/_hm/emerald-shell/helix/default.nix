{
  programs.helix = {
    enable = true;
    defaultEditor = true;
    settings = import ./settings.nix;
  };
}
