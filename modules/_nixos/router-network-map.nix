# The physical wiring drawn on the router dashboard's Network page
# (docs/network-map.md). State is live; the cables are declared here.
{ fleet }:
{ config, ... }:
let
  inherit (fleet) hosts;
  lanAddress = name: builtins.head (builtins.split "/" hosts.${name}.router.lanAddress);
  elitedeskPorts = hosts.elitedesk.router.devices;
  # ifIndex equals the front-panel port number on all three readable switches,
  # except the HP's uplink A2, which is 50.
  port = ifIndex: { name = toString ifIndex; inherit ifIndex; };
  on = node: parentPort: { inherit node parentPort; };
  # An inventory device: its address comes from inventory/hosts.nix.
  device = name: kind: uplink: {
    inherit kind uplink;
    address = hosts.${name}.addresses.ip;
    macAddress = if hosts.${name}.dhcpReservation == null then null else hosts.${name}.dhcpReservation.macAddress;
  };
  guess = note: node: node // { confirmed = false; inherit note; };
in
{
  services.router-dashboard.topology = {
    observer = config.networking.hostName;

    nodes = {
      internet = { kind = "internet"; address = "1.1.1.1"; };
      modem = { label = "ISP modem"; kind = "modem"; managed = false; uplink.node = "internet"; };
      wan-switch = {
        label = "WAN switch";
        kind = "switch";
        managed = false;
        uplink.node = "modem";
        note = "Unmanaged, carries WAN traffic only.";
      };
      wan-converter = guess "docs/router-election.md calls it transitional; it may have been removed." {
        label = "WAN media converter";
        kind = "switch";
        managed = false;
        uplink.node = "wan-switch";
      };
      elitedesk = {
        kind = "router";
        address = lanAddress "elitedesk";
        uplink = { node = "wan-converter"; ownPort.name = elitedeskPorts.wan.name; };
      };

      # The Dell answers no SNMP. The YuanLey sees it, elitedesk and the
      # AirPort Extreme through one port, so those must meet at the Dell.
      sw-dell-n1124t-on = guess "Its ports cannot be read; elitedesk's place on it is worked out from the YuanLey's address table."
        (device "sw-dell-n1124t-on" "switch" (on "elitedesk" { inherit (elitedeskPorts.lan) name; }));
      atiyas-airport-extreme = guess "Seen through the Dell's uplink; its own port is unknown."
        (device "atiyas-airport-extreme" "ap" (on "sw-dell-n1124t-on" { }));
      sw-yuanley-ys100-0008ms = { label = "sw-yuanley (core)"; } // device "sw-yuanley-ys100-0008ms" "switch" {
        node = "sw-dell-n1124t-on";
        parentPort.name = "Te1/0/3";
        ownPort = port 3;
      };

      quartz = device "quartz" "server" (on "sw-yuanley-ys100-0008ms" (port 1));
      router-backup = { kind = "vm"; address = lanAddress "router-backup"; uplink.node = "quartz"; };
      podman = device "podman" "vm" { node = "quartz"; };
      authentik-host = device "authentik-host" "vm" { node = "quartz"; };
      phoenix = device "phoenix" "device" (on "sw-yuanley-ys100-0008ms" (port 2));
      pve-rog = device "pve-rog" "server" (on "sw-yuanley-ys100-0008ms" (port 5));
      synology-dsm = device "synology-dsm" "storage" { node = "pve-rog"; };
      scrypted-lxc = device "scrypted-lxc" "vm" { node = "pve-rog"; };
      pyrite = device "pyrite" "device" (on "sw-yuanley-ys100-0008ms" (port 7));

      sw-main = device "sw-main" "switch" {
        node = "sw-yuanley-ys100-0008ms";
        parentPort = port 8;
        ownPort = port 5;
      };
      emerald = device "emerald" "server" (on "sw-main" (port 3));
      sw-dell-powerconnect = device "sw-dell-powerconnect" "switch" (on "sw-main" (port 6));
      sw-cisco-sg300-52p = device "sw-cisco-sg300-52p" "switch" {
        node = "sw-main";
        parentPort = port 4;
        ownPort.name = "gi5";
      };
      amethyst = device "amethyst" "device" (on "sw-cisco-sg300-52p" { });
      "420doorbell" = device "420doorbell" "device" (on "sw-cisco-sg300-52p" { });
      lutron-bridge-1 = device "lutron-bridge-1" "device" (on "sw-cisco-sg300-52p" { });

      sw-hp-2910al-48g-poe = device "sw-hp-2910al-48g-poe" "switch" {
        node = "sw-yuanley-ys100-0008ms";
        parentPort = port 4;
        ownPort = { name = "A2"; ifIndex = 50; };
      };
      lattitude = device "lattitude" "device" (on "sw-hp-2910al-48g-poe" (port 31));
      ap-ruqayya = device "ap-ruqayya" "ap" (on "sw-hp-2910al-48g-poe" (port 36));
      phoenix-hp-m477 = device "phoenix-hp-m477" "device" (on "sw-hp-2910al-48g-poe" (port 48));
      sw-linksys-srw224p = device "sw-linksys-srw224p" "switch" {
        node = "sw-hp-2910al-48g-poe";
        parentPort = port 43;
        ownPort.name = "25";
      };
      ap-nosheen-bedroom = device "ap-nosheen-bedroom" "ap" (on "sw-linksys-srw224p" { });
      ap-nosheen-living = device "ap-nosheen-living" "ap" (on "sw-linksys-srw224p" { });
      "418doorbell" = device "418doorbell" "device" (on "sw-linksys-srw224p" { });
      lutron-bridge-2 = guess "Seen through the HP's port 43, so on the Linksys or something behind it."
        (device "lutron-bridge-2" "device" (on "sw-linksys-srw224p" { }));
      anwers-time-capsule = guess "Seen through the HP's port 43, so on the Linksys or something behind it."
        (device "anwers-time-capsule" "storage" (on "sw-linksys-srw224p" { }));
    };

    extraLinks = [
      { a = "wan-switch"; b = "quartz"; label = "backup WAN"; }
      { a = "elitedesk"; b = "quartz"; aPort.name = "eno1"; label = "HA sync"; }
    ];
  };
}
