{
  den.aspects.oxidezap.nixos =
    { pkgs, ... }:
    {
      environment.systemPackages = [ (pkgs.callPackage ../_packages/oxidezap.nix { }) ];
    };
}
