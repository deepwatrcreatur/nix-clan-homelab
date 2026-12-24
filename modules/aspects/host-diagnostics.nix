# Hardware, performance and network-path tools for physical hosts, on top of
# nixos-base's utility-packages.nix.
# WHY: system-wide rather than in Home Manager, so root has them and they
# survive a broken user profile.
{
  den.aspects.host-diagnostics.nixos =
    { pkgs, ... }:
    {
      programs.mtr.enable = true;

      # WHY: no bpftrace: it pulls in about 1 GB of clang (2026-12-24). Run it
      # on demand with comma.
      environment.systemPackages = with pkgs; [
        conntrack-tools
        iftop
        lm_sensors
        parted
        perf
        sqlite
        traceroute
      ];
    };
}
