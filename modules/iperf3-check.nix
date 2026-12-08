# WHY: clan disables wait-online, so emerald's iperf3 must wait for the LAN
# route itself and must not hit the systemd start limit at boot
# (docs/emerald-migration.md).
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      unit = config.flake.nixosConfigurations.emerald.config.systemd.services.iperf3;
    in
    {
      checks.iperf3-boot-wait =
        assert unit.unitConfig.StartLimitIntervalSec == 0;
        pkgs.runCommand "iperf3-boot-wait" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
          grep -q 'for _ in {1..60}' ${unit.serviceConfig.ExecStart} || {
            echo "iperf3 start script no longer waits for the LAN route"; exit 1
          }
          bash -n ${unit.serviceConfig.ExecStart}
          touch $out
        '';
    };
}
