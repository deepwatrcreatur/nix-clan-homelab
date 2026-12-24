{ config, lib, pkgs, ... }:

{
  networking = {
    hostName = "phoenix";
    networkmanager.enable = true;

    firewall = {
      enable = true;
      allowedTCPPorts = [
        24800
        631
        5201
      ];
    };

    networkmanager.dns = "systemd-resolved";
  };

  # This host is NetworkManager-managed, so the shared systemd-networkd module
  # should not gate activation on networkd wait-online here.
  systemd.network.enable = lib.mkForce false;
  systemd.network.wait-online.enable = lib.mkForce false;

  # Preserve the existing NetworkManager profile contents (including custom IPv4
  # addressing) but ensure IPv6 uses SLAAC with stable-privacy addresses.
  systemd.services.networkmanager-ens18-ipv6 = {
    description = "Ensure NetworkManager ens18 uses SLAAC IPv6";
    after = [ "NetworkManager.service" ];
    wants = [ "NetworkManager.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      method="$(${pkgs.networkmanager}/bin/nmcli -g ipv6.method connection show ens18 2>/dev/null || true)"
      addr_gen="$(${pkgs.networkmanager}/bin/nmcli -g ipv6.addr-gen-mode connection show ens18 2>/dev/null || true)"

      if [ -z "$method" ]; then
        echo "NetworkManager connection ens18 not found; skipping IPv6 profile adjustment."
        exit 0
      fi

      if [ "$method" != "auto" ] || [ "$addr_gen" != "stable-privacy" ]; then
        ${pkgs.networkmanager}/bin/nmcli connection modify ens18 \
          ipv6.method auto \
          ipv6.addr-gen-mode stable-privacy
      fi
    '';
  };

  # WHY: phoenix had three NICs on the one 10.10.0.0/16 LAN (onboard enp78s0,
  # the 10G SFP+ port with the reserved 10.10.11.92, and Wi-Fi). The NixOS
  # firewall's strict reverse-path check drops packets that arrive on any
  # interface other than the one the reply route uses, so only whichever NIC
  # held the lowest metric answered, and that flipped with link-up order.
  # Leaving the onboard port unmanaged makes the reserved 10G port the only
  # wired LAN address. Wi-Fi stays as a fallback; NetworkManager gives it
  # metric 600, so it only carries traffic when the wired link is down.
  # GOTCHA: matched by MAC, not name, so a renamed interface stays unmanaged.
  networking.networkmanager.unmanaged = [ "mac:d8:5e:d3:0a:1b:db" ];

  # WHY: ConnectX-4 Lx port 1 is direct-cabled via 25GBASE-SR fiber to pyrite's
  # ConnectX-4 Lx port 1 (192.168.80.2/24). never-default keeps all LAN/WAN
  # routing on the 10G LAN port; matched by MAC so interface renames do not break it.
  networking.networkmanager.ensureProfiles.profiles.pyrite-25g = {
    connection = {
      id = "pyrite-25g";
      type = "ethernet";
      autoconnect = true;
    };
    ethernet.mac-address = "24:8A:07:8D:66:87";
    ipv4 = {
      method = "manual";
      address1 = "192.168.80.1/24";
      never-default = true;
    };
    ipv6.method = "link-local";
  };

  services.tailscale.enable = true;
}
