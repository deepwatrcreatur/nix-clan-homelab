# quartz: pve-strix rebuilt bare metal (ASUS ROG Strix B450-F, Ryzen 5 3600).
# Runs homeserver's services and Incus; its only guest so far is the standby
# router VM router-backup. Not a router itself.
# WHY: docs/decisions/0008-quartz-router-vm.md
{ config, den, lib, ... }:
let
  routerBackup = config.homelab.hosts.router-backup.router.devices;
  # 82599ES port 0 to the switch SFP+ (LAN); port 1 is unused.
  lanPortMac = "90:e2:ba:6c:e0:48";
  sparePortMac = "90:e2:ba:6c:e0:49";
  # WHY: the sync network (VRRP/conntrackd, router-backup's management) runs
  # on the I226 card's other RJ45 port, bridged on the host rather than passed
  # through (2026-12-23). The onboard I211 cannot be passed through: it shares
  # IOMMU group 18 with the 82599.
  syncPortMac = "02:76:c6:01:2a:af";
  # INVARIANT: the I226 port whose permanent MAC is routerBackup.wan.mac
  # (checked 2026-12-19). It sits alone in its IOMMU group behind the card's
  # own PCIe switch, so Incus can pass it through.
  wanPciAddress = "0000:0a:00.0";
in
{
  den.aspects.quartz = {
    includes = with den.aspects; [
      nixos-base
      console-password
      nix-cache-auth
      remote-builder-client
      home-manager-users
      host-diagnostics
      homeserver-services
    ];

    nixos = {
      imports = [ ../../machines/quartz/disko.nix ];
      system.stateVersion = "26.05";
      time.timeZone = "America/Toronto";

      boot.kernelParams = [
        "amd_iommu=on"
        "iommu=pt"
      ];
      boot.kernelModules = [ "vfio-pci" ];

      networking.useNetworkd = true;
      # WHY: its switch port forwards about 32 s after link-up (spanning
      # tree without a fast-start edge port), so DHCP lands at ~40 s and the
      # fleet's 30 s wait failed on the first boot (2026-12-21).
      systemd.network.wait-online.timeout = lib.mkForce 90;
      # WHY: Incus on NixOS requires the nftables firewall backend.
      networking.nftables.enable = true;
      # GOTCHA: Incus enables br_netfilter, so bridged frames pass the host's
      # reverse-path filter. quartz has no route to the sync subnet on
      # br-sync (no address there), so the strict check dropped every packet
      # router-backup sent over it (2026-12-23). The host is only a switch on
      # that bridge.
      networking.firewall.extraReversePathFilterRules = ''
        iifname "br-sync" accept
      '';

      systemd.network = {
        # GOTCHA: at 2500 Mb/s this I226 port drops its link within 4 ms of
        # every link-up on the current switch, with two different cables
        # (2026-12-23); capped at 1000BASE-T it holds. Sync traffic is small.
        # Only the first matching .link file applies, so this one keeps the
        # default naming and MAC policies or the port would lose its name.
        links."10-sync-port" = {
          matchConfig.PermanentMACAddress = syncPortMac;
          linkConfig = {
            NamePolicy = "keep kernel database onboard slot path";
            AlternativeNamesPolicy = "database onboard slot path mac";
            MACAddressPolicy = "persistent";
            Advertise = [ "1000baset-full" ];
          };
        };
        netdevs = {
          # WHY: the bridge keeps port 0's MAC, so the Kea reservation for
          # that MAC (inventory dhcpReservation) gives quartz its address.
          "20-br-lan".netdevConfig = {
            Kind = "bridge";
            Name = "br-lan";
            MACAddress = lanPortMac;
          };
          "20-br-sync".netdevConfig = {
            Kind = "bridge";
            Name = "br-sync";
          };
        };
        networks = {
          # GOTCHA: match the permanent MAC; br-lan carries the same MAC and a
          # plain MACAddress match would enslave the bridge to itself.
          "30-lan-port" = {
            matchConfig.PermanentMACAddress = lanPortMac;
            networkConfig.Bridge = "br-lan";
          };
          # INVARIANT: br-sync has one physical port. It runs no spanning
          # tree, so two ports cabled to one switch would loop.
          "30-sync-port" = {
            matchConfig.PermanentMACAddress = syncPortMac;
            networkConfig.Bridge = "br-sync";
            linkConfig.RequiredForOnline = "no";
          };
          # WHY: facter's per-NIC 40-*.network files run DHCP on every port;
          # a spare port cabled by mistake must not join the LAN on its own.
          "30-spare-port" = {
            matchConfig.PermanentMACAddress = sparePortMac;
            linkConfig.Unmanaged = true;
          };
          # SECURITY: the WAN port belongs to router-backup. The host never
          # configures it, even before Incus binds it to vfio-pci.
          "10-wan-passthrough" = {
            matchConfig.PermanentMACAddress = routerBackup.wan.mac;
            linkConfig.Unmanaged = true;
          };
          "40-br-lan" = {
            matchConfig.Name = "br-lan";
            networkConfig = {
              DHCP = "yes";
              IPv6AcceptRA = true;
            };
            # WHY: short names (attic-cache, the substituter) need the
            # router's search domain, as in lxc-networking.nix.
            dhcpV4Config.UseDomains = true;
            # WHY: quartz took over homeserver's services and its address
            # (nch-sny.76.7), so clients, bookmarks and Caddy that use
            # 10.10.11.69 or the homeserver/semaphore names keep working.
            # The LXC that held it was deleted on 2026-12-23; the archived
            # `homeserver` inventory entry keeps the address reserved for quartz.
            address = [ "${config.homelab.hosts.homeserver.addresses.ip}/16" ];
            linkConfig.RequiredForOnline = "routable";
          };
          # WHY: the sync network is router-backup's management link to
          # elitedesk; the host holds no address there.
          "40-br-sync" = {
            matchConfig.Name = "br-sync";
            networkConfig = {
              LinkLocalAddressing = "no";
              ConfigureWithoutCarrier = true;
            };
            linkConfig.RequiredForOnline = "no";
          };
        };
      };

      virtualisation.incus = {
        enable = true;
        # WHY: declares the pool and router-backup's profile; the instance is
        # created once with `incus init router-backup --empty --vm
        # --profile router-backup` (nch-sny.76.5). Preseed cannot declare
        # instances.
        preseed = {
          storage_pools = [
            {
              name = "default";
              driver = "btrfs";
              config.source = "/var/lib/incus-pool";
            }
          ];
          profiles = [
            {
              name = "router-backup";
              description = "Standby VRRP router (docs/decisions/0008-quartz-router-vm.md)";
              config = {
                "boot.autostart" = "true";
                "limits.cpu" = "2";
                "limits.memory" = "4GiB";
                # WHY: NixOS's GRUB is unsigned.
                "security.secureboot" = "false";
              };
              devices = {
                root = {
                  type = "disk";
                  path = "/";
                  pool = "default";
                  size = "32GiB";
                };
                wan = {
                  type = "pci";
                  address = wanPciAddress;
                };
                # INVARIANT: hwaddr comes from router-backup's inventory
                # devices, which pin its interface names by MAC.
                lan = {
                  type = "nic";
                  nictype = "bridged";
                  parent = "br-lan";
                  hwaddr = routerBackup.lan.mac;
                };
                management = {
                  type = "nic";
                  nictype = "bridged";
                  parent = "br-sync";
                  hwaddr = routerBackup.management.mac;
                };
              };
            }
          ];
        };
      };

      users.users.deepwatrcreatur.extraGroups = [ "incus-admin" ];
    };

    provides.deepwatrcreatur.includes = [ den.aspects.user-operator ];
  };
}
