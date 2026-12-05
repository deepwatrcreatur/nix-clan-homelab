# den/aspects/vpn-unlimited-client.nix
# VPN Unlimited (KeepSolid) client aspect for desktops.
# Integrates the official Flathub Flatpak (com.keepsolid.VpnUnlimited) with
# host NetworkManager via D-Bus for WireGuard tunnel establishment.
{ ... }:
{
  pkgs,
  lib,
  ...
}:
let
  vpnUnlimitedDesktopItem = pkgs.makeDesktopItem {
    name = "com.keepsolid.VpnUnlimited";
    desktopName = "VPN Unlimited";
    genericName = "VPN Client";
    comment = "KeepSolid VPN Unlimited Client";
    exec = "vpn-unlimited";
    icon = "com.keepsolid.VpnUnlimited";
    terminal = false;
    categories = [
      "Network"
      "Security"
    ];
  };

  vpnUnlimitedLauncher = pkgs.writeShellScriptBin "vpn-unlimited" ''
    if ! ${pkgs.flatpak}/bin/flatpak list --app | grep -q "com.keepsolid.VpnUnlimited"; then
      echo "Installing VPN Unlimited flatpak from Flathub..."
      ${pkgs.flatpak}/bin/flatpak install -y --or-update --noninteractive flathub com.keepsolid.VpnUnlimited
    fi
    exec ${pkgs.flatpak}/bin/flatpak run com.keepsolid.VpnUnlimited "$@"
  '';
  # WHY: clan-core disables NetworkManager-wait-online ("online" is a broken
  # concept), so network-online.target is reached before DNS works and these
  # Flathub fetches failed on every boot. Retry until the network is usable.
  retryUntilOnline = {
    Restart = "on-failure";
    RestartSec = "10s";
  };
  retryLimits = {
    StartLimitIntervalSec = "10min";
    StartLimitBurst = 20;
  };
in
{
  services.flatpak.enable = true;

  environment.systemPackages = [
    pkgs.wireguard-tools
    vpnUnlimitedLauncher
    vpnUnlimitedDesktopItem
  ];

  # Configure Flathub repository for Flatpak
  systemd.services.flatpak-repo-flathub = {
    description = "Configure Flathub repository for Flatpak";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.flatpak ];
    unitConfig = retryLimits;
    serviceConfig = retryUntilOnline // {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo";
    };
  };

  # WHY: the app saves its WireGuard tunnels as NetworkManager keyfiles
  # (id=vpn-<n>-<random>) with autoconnect on but no peer endpoint; the app
  # fills the endpoint in only when it connects. At boot NetworkManager then
  # raised a tunnel that never handshakes yet captured 0.0.0.0/0, ::/0 and
  # DNS `~.`, leaving phoenix without internet (2026-12-05). The profiles are
  # runtime state, so force autoconnect off before NetworkManager reads them.
  # GOTCHA: ordering only (wantedBy/before), never Requires: if this fails,
  # one stale tunnel may autoconnect (the old behaviour), whereas a hard
  # dependency would keep NetworkManager, and all networking, down.
  systemd.services.vpn-unlimited-no-autoconnect = {
    description = "Keep VPN Unlimited WireGuard profiles from autoconnecting";
    wantedBy = [ "NetworkManager.service" ];
    before = [ "NetworkManager.service" ];
    unitConfig.ConditionDirectoryNotEmpty = "/etc/NetworkManager/system-connections";
    path = [
      pkgs.gawk
      pkgs.gnugrep
      pkgs.coreutils
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      # WHY: overridable so checks.vpn-unlimited-no-autoconnect can run this on fixtures.
      dir=''${NM_KEYFILE_DIR:-/etc/NetworkManager/system-connections}
      # GOTCHA: GKeyFile trims spaces around "=", so match `key = value` too.
      ws='[[:space:]]*'
      failed=0
      for f in "$dir"/*.nmconnection; do
        [ -f "$f" ] || continue
        grep -qE "^''${ws}type''${ws}=''${ws}wireguard''${ws}$" "$f" || continue
        grep -qE "^''${ws}id''${ws}=''${ws}vpn-[0-9]+-" "$f" || continue
        # Drop every autoconnect line in [connection], then add autoconnect=false.
        # INVARIANT: NetworkManager ignores keyfiles not owned by root with mode 0600.
        # A failed write leaves the original file untouched (rename only on success).
        if awk '
              /^[[:space:]]*\[/ { sec = $0; gsub(/[[:space:]]/, "", sec) }
              sec == "[connection]" && /^[[:space:]]*autoconnect[[:space:]]*=/ { next }
              { print }
              sec == "[connection]" && /^[[:space:]]*\[/ { print "autoconnect=false" }
            ' "$f" > "$f.tmp" \
          && chmod 600 "$f.tmp" && mv "$f.tmp" "$f"; then
          :
        else
          rm -f "$f.tmp"
          echo "could not disable autoconnect in $f" >&2
          failed=1
        fi
      done
      exit "$failed"
    '';
  };

  # Automatically install or update VPN Unlimited Flatpak
  systemd.services.flatpak-install-vpn-unlimited = {
    description = "Install VPN Unlimited Flatpak from Flathub";
    wantedBy = [ "multi-user.target" ];
    after = [
      "flatpak-repo-flathub.service"
      "network-online.target"
    ];
    wants = [
      "flatpak-repo-flathub.service"
      "network-online.target"
    ];
    path = [ pkgs.flatpak ];
    unitConfig = retryLimits;
    serviceConfig = retryUntilOnline // {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.flatpak}/bin/flatpak install -y --or-update --noninteractive flathub com.keepsolid.VpnUnlimited";
    };
  };
}
