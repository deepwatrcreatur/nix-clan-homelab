{ inputs, ... }:
{
  den.aspects.user-rom.homeManager =
    { pkgs, ... }:
    {
      home.packages = [ inputs.rom.packages.${pkgs.stdenv.hostPlatform.system}.rom ];
    };
}
