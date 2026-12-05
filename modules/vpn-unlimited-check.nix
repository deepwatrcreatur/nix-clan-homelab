# WHY: run phoenix's real vpn-unlimited-no-autoconnect unit script on sample
# keyfiles: only VPN Unlimited WireGuard tunnels (id=vpn-<n>-...) lose
# autoconnect, including `key = value` spacing, other profiles are
# untouched, and files stay 0600.
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      services = config.flake.nixosConfigurations.phoenix.config.systemd.services;
      unit = services.vpn-unlimited-no-autoconnect;
      # WHY: clan disables wait-online, so the Flathub units must retry (nch-sny.69).
      retries = name: services.${name}.serviceConfig.Restart == "on-failure";
    in
    {
      checks.vpn-unlimited-no-autoconnect =
        assert retries "flatpak-repo-flathub";
        assert retries "flatpak-install-vpn-unlimited";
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
            printf '[connection] \n type = wireguard\nid = vpn-9-Sp\n autoconnect = true\nautoconnect-priority=5\n\n[ipv6]\nmethod=auto\n' > "$d/vpn-9-Sp.nmconnection"
            printf '[connection]\nid=home-wg\ntype=wireguard\nautoconnect=true\n' > "$d/home-wg.nmconnection"
            printf '[connection]\nid=Wired connection 2\ntype=ethernet\n' > "$d/wired.nmconnection"
            cp "$d/home-wg.nmconnection" home-wg.orig
            cp "$d/wired.nmconnection" wired.orig

            NM_KEYFILE_DIR=$d ${unit.serviceConfig.ExecStart}

            for f in vpn-2-VijlVBhY vpn-7-AbC vpn-9-Sp; do
              grep -qx 'autoconnect=false' "$d/$f.nmconnection" || { echo "$f: autoconnect not disabled"; cat "$d/$f.nmconnection"; exit 1; }
              [ "$(grep -cE '^[[:space:]]*autoconnect[[:space:]]*=' "$d/$f.nmconnection")" = 1 ] || { echo "$f: duplicate autoconnect"; exit 1; }
              [ "$(stat -c %a "$d/$f.nmconnection")" = 600 ] || { echo "$f: mode not 600"; exit 1; }
            done
            grep -qx 'private-key=x' "$d/vpn-2-VijlVBhY.nmconnection"
            grep -qx 'autoconnect-priority=5' "$d/vpn-9-Sp.nmconnection"
            cmp home-wg.orig "$d/home-wg.nmconnection"
            cmp wired.orig "$d/wired.nmconnection"
            touch $out
          '';
    };
}
