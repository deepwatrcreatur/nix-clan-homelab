/**
  Phoenix networking. `primaryMac` is the NIC holding phoenix's Kea
  reservation (inventory `dhcpReservation.macAddress`).
*/
{ primaryMac }:
{ lib, ... }:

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

    # WHY: bound by MAC, not interface name or profile id, so renames and
    # NM's auto "Wired connection N" profiles cannot detach it (the old
    # nmcli script matched a profile id that no longer existed). Metric 50
    # keeps the reserved address ahead of the other NICs' DHCP routes.
    networkmanager.ensureProfiles.profiles.primary-lan = {
      connection = {
        id = "primary-lan";
        type = "ethernet";
        autoconnect = true;
        autoconnect-priority = 100;
      };
      ethernet.mac-address = primaryMac;
      ipv4 = {
        method = "auto";
        route-metric = 50;
      };
      ipv6 = {
        method = "auto";
        addr-gen-mode = "stable-privacy";
        route-metric = 50;
      };
    };
  };

  # This host is NetworkManager-managed, so the shared systemd-networkd module
  # should not gate activation on networkd wait-online here.
  systemd.network.enable = lib.mkForce false;
  systemd.network.wait-online.enable = lib.mkForce false;

  services.tailscale.enable = true;
}
