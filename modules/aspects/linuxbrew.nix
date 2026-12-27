{ den, inputs, ... }:
{
  den.aspects.linuxbrew = {
    nixos =
      { options, pkgs, ... }:
      {
        imports = [ inputs.nix-linuxbrew.nixosModules.default ];

        # WHY: brew resets PATH to /usr/bin:/bin, whatever the caller set. Without
        # find, `brew list` fails and installed formulae look missing; without
        # ssh, taps fail to clone (git rewrites GitHub URLs to SSH); without
        # locale, brew falls back to LC_ALL=C and Ruby fails on UTF-8 formulae.
        programs.linuxbrew.compatSymlinks = options.programs.linuxbrew.compatSymlinks.default ++ [
          [ "${pkgs.findutils}/bin/find" "/usr/bin/find" ]
          [ "${pkgs.openssh}/bin/ssh" "/usr/bin/ssh" ]
          [ "${pkgs.glibc.bin}/bin/locale" "/usr/bin/locale" ]
        ];
      };
    provides.deepwatrcreatur.homeManager.imports = [
      (import ../_hm/linuxbrew.nix { inherit inputs; })
    ];
  };
}
