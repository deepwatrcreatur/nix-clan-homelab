# WHY: Anomaly's Hex local voice dictation on Linux desktops, from upstream's
# Home Manager module (decision 0003). It starts with the graphical session
# (niri on phoenix starts graphical-session.target) and downloads its
# transcription model from a user service, never during activation.
{ inputs, ... }:
{
  den.aspects.hex-dictation.provides.deepwatrcreatur.homeManager =
    { lib, ... }:
    {
      imports = [ inputs.hex.homeManagerModules.default ];

      programs.hex = {
        enable = lib.mkDefault true;
        autostart = lib.mkDefault true;
      };
    };
}
