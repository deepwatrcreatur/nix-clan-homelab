# WHY: run phoenix's real vpn-unlimited-no-autoconnect unit script on sample
# keyfiles: only VPN Unlimited WireGuard tunnels (id=vpn-<n>-...) lose
# autoconnect, other profiles are untouched, and files stay 0600.
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      unit = config.flake.nixosConfigurations.phoenix.config.systemd.services.vpn-unlimited-no-autoconnect;
    in
    {
      checks.vpn-unlimited-no-autoconnect =
        pkgs.runCommand "vpn-unlimited-no-autoconnect"
          {
            nativeBuildInputs = [
              pkgs.gawk
              pkgs.gnugrep
              pkgs.diffutils
            ];
          }
          ''
            d=$PWD/keyfiles; mkdir "$d"
            printf '[connection]\nid=vpn-2-VijlVBhY\ntype=wireguard\nautoconnect=true\ninterface-name=vpn-2-VijlVBhY\n\n[wireguard]\nprivate-key=x\n' > "$d/vpn-2-VijlVBhY.nmconnection"
            printf '[connection]\nid=vpn-7-AbC\ntype=wireguard\n\n[ipv4]\nmethod=manual\n' > "$d/vpn-7-AbC.nmconnection"
            printf '[connection]\nid=home-wg\ntype=wireguard\nautoconnect=true\n' > "$d/home-wg.nmconnection"
            printf '[connection]\nid=Wired connection 2\ntype=ethernet\n' > "$d/wired.nmconnection"
            cp "$d/home-wg.nmconnection" home-wg.orig
            cp "$d/wired.nmconnection" wired.orig

            NM_KEYFILE_DIR=$d ${unit.serviceConfig.ExecStart}

            for f in vpn-2-VijlVBhY vpn-7-AbC; do
              grep -qx 'autoconnect=false' "$d/$f.nmconnection" || { echo "$f: autoconnect not disabled"; cat "$d/$f.nmconnection"; exit 1; }
              [ "$(grep -c '^autoconnect=' "$d/$f.nmconnection")" = 1 ] || { echo "$f: duplicate autoconnect"; exit 1; }
              [ "$(stat -c %a "$d/$f.nmconnection")" = 600 ] || { echo "$f: mode not 600"; exit 1; }
            done
            grep -qx 'private-key=x' "$d/vpn-2-VijlVBhY.nmconnection"
            cmp home-wg.orig "$d/home-wg.nmconnection"
            cmp wired.orig "$d/wired.nmconnection"
            touch $out
          '';
    };
}
