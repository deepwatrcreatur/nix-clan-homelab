{
  "418doorbell" = {
    kind = "appliance";
    addresses.ip = "10.10.10.59";
    description = "418 entrance doorbell camera";
    includeSsh = false;
    dhcpReservation = { macAddress = "ec:71:db:c6:f4:f3"; scope = "LAN"; };
  };

  "420doorbell" = {
    kind = "appliance";
    addresses.ip = "10.10.10.60";
    description = "420 entrance doorbell camera";
    includeSsh = false;
    dhcpReservation = { macAddress = "ec:71:db:04:df:fd"; scope = "LAN"; };
  };

  amethyst = {
    kind = "darwin";
    system = "x86_64-darwin";
    addresses.ip = "10.10.11.163";
    sshUser = "deepwatrcreatur";
    dhcpReservation = { macAddress = "d0:50:99:8c:5f:9b"; scope = "LAN"; };
    description = "Amethyst macOS workstation (ASRock Z170 Gaming-ITX/ac, formerly router)";
  };

  anwers-time-capsule = {
    kind = "appliance";
    addresses.ip = "10.10.18.24";
    description = "Anwer's AirPort Time Capsule";
    includeSsh = false;
    dhcpReservation = { macAddress = "00:26:bb:6d:fb:4e"; scope = "LAN"; };
  };

  ap-nosheen-bedroom = {
    kind = "appliance";
    addresses.ip = "10.10.18.22";
    description = "AP11 Nosheen Bedroom";
    includeSsh = false;
    dhcpReservation = { macAddress = "FC:7F:F1:CC:E1:CA"; scope = "LAN"; };
  };

  ap-nosheen-living = {
    kind = "appliance";
    addresses.ip = "10.10.18.21";
    description = "AP22 Nosheen Living Room";
    includeSsh = false;
    dhcpReservation = { macAddress = "A8:5B:F7:C2:0A:42"; scope = "LAN"; };
  };

  ap-ruqayya = {
    kind = "appliance";
    addresses.ip = "10.10.18.20";
    description = "AP25 Ruqayya Bedroom";
    includeSsh = false;
    dhcpReservation = { macAddress = "54:D7:E3:C7:51:80"; scope = "LAN"; };
  };

  apt-cache = {
    kind = "other";
    addresses.ip = "10.10.11.42";
    aliases = [ "apt-proxy" ];
    description = "APT caching proxy (Incus container on quartz)";
    includeSsh = false;
    roles = [ "lxc" ];
  };

  atiyas-airport-extreme = {
    kind = "appliance";
    addresses.ip = "10.10.18.23";
    description = "AirPort Express/Extreme switch";
    includeSsh = false;
    dhcpReservation = { macAddress = "f8:1e:df:f7:54:8c"; scope = "LAN"; };
  };

  authentik-host = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.70";
    sshUser = "deepwatrcreatur";
    description = "Dedicated Authentik identity host (Incus container on quartz)";
    migrated = true;
    dhcpReservation = { macAddress = "BC:24:11:A4:01:6F"; scope = "LAN"; };
    roles = [
      "remoteBuilderClient"
      "lxc"
      "backup"
    ];
  };

  elitedesk = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.sshHostname = "192.168.100.98";
    sshUser = "deepwatrcreatur";
    description = "Bare-metal primary router (HP EliteDesk); replaced router on 2026-11-24";
    migrated = true;
    router = {
      # WHY: lone VRRP member (docs/router-vrrp.md) since router retired on
      # 2026-12-09 (nch-m0m.1); keepalived adds the gateway 10.10.10.1 next
      # to lanAddress while MASTER, and a future member pairs without a
      # mode change.
      mode = "vrrp";
      # ConnectX-4 Lx (mlx5) since 2026-11-20, replacing the X520 that
      # dropped off PCIe twice (nch-sny.31). Port 0 has the LAN DAC, port 1
      # the WAN 10G-SR optic: the reverse of the X520 layout.
      devices = {
        wan = {
          name = "enp1s0f1np1";
          mac = "ec:0d:9a:49:a8:1f";
        };
        lan = {
          name = "enp1s0f0np0";
          mac = "ec:0d:9a:49:a8:1e";
        };
        management = {
          name = "eno1";
          mac = "24:be:05:06:9b:09";
        };
      };
      lanAddress = "10.10.10.4/16";
      managementAddress = "192.168.100.98/24";
      # WHY: router's WAN identity as the modem sees it (MAC, DUID-EN from its
      # machine-id, IAID). The primary keeps presenting it so the IPv4 lease
      # and the /56 survive the move off router.
      # Read from `networkctl status enp6s17` on router, 2026-11-22.
      takeover = {
        wanMac = "02:76:c6:01:2a:b0";
        dhcpDuidRawData = "00:00:ab:11:05:d7:c4:8d:af:eb:0b:c9";
        dhcpIaid = 227970921; # 0x0d968f69
      };
      wanBandwidth = "2.5Gbit";
      # WHY: preferred primary (docs/router-election.md).
      vrrpPriority = 110;
      # INVARIANT: every VRRP member lists the same labels; whichever member
      # is MASTER runs inadyn for them.
      ddnsServices = [ "@" "homelab" "authentik" "paperless" "scrypted" "status" ];
    };
    roles = [
      "router"
      "backup"
    ];
  };

  emerald = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.55";
    sshUser = "deepwatrcreatur";
    aliases = [
      "tomahawk"
      "attic-cache"
      "cache"
      "nix-cache"
    ];
    description = "Nix binary cache server on baremetal (MSI Tomahawk)";
    dhcpReservation = { macAddress = "34:5a:60:01:5e:f8"; scope = "LAN"; };
    migrated = true;
    roles = [
      "cacheServer"
      "desktop"
    ];
  };

  homeassistant = {
    kind = "other";
    addresses.ip = "10.10.11.84";
    aliases = [ "ha" ];
    description = "Home Assistant (Podman container on podman host)";
    includeSsh = false;
  };

  homeserver = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.69";
    sshUser = "deepwatrcreatur";
    description = "Retired homeserver LXC (pve-rog CT 569, deleted 2026-12-23); its address now belongs to quartz";
    # WHY: retired 2026-12-21 (nch-sny.76.7): quartz runs its services and
    # answers on its address and names (quartz's aliases, modules/hosts/quartz.nix).
    # INVARIANT: keep this entry while quartz holds 10.10.11.69: it is that
    # address's only record in the inventory (Caddy, Homepage, quartz-check).
    archived = true;
    roles = [
      "remoteBuilderClient"
      "lxc"
    ];
  };

  infisical = {
    kind = "other";
    addresses.hostname = "infisical.deepwatercreature.com";
    sshUser = "deepwatrcreatur";
    description = "Secrets management";
  };

  lattitude = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.47";
    sshUser = "deepwatrcreatur";
    description = "Latitude laptop - Sway desktop kiosk (migrated)";
    dhcpReservation = { macAddress = "fc:15:b4:03:06:0a"; scope = "LAN"; };
    # Unified retired its system definition (unified #257); this repo owns it.
    migrated = true;
    roles = [
      "remoteBuilderClient"
      "desktop"
    ];
  };

  lutron-bridge-1 = {
    # WHY: smart-home hubs start at 10.10.18.30, after the switches and APs.
    # On a pool address the bridge moved after a power cut on 2026-12-28 while an
    # iPhone took its old one.
    kind = "appliance";
    addresses.ip = "10.10.18.30";
    description = "Lutron Smart Bridge 067f7e1f, paired with Home Assistant";
    includeSsh = false;
    dhcpReservation = { macAddress = "cc:33:31:1a:fe:c9"; scope = "LAN"; };
  };

  lutron-bridge-2 = {
    kind = "appliance";
    addresses.ip = "10.10.18.31";
    description = "Lutron Smart Bridge 067d1617";
    includeSsh = false;
    dhcpReservation = { macAddress = "e0:92:8f:4e:c7:ae"; scope = "LAN"; };
  };

  macminim4 = {
    kind = "darwin";
    system = "aarch64-darwin";
    sshUser = "deepwatrcreatur";
    includeSsh = false;
    # WHY: gifted away; no longer part of the homelab fleet.
    archived = true;
    description = "Mac mini M4";
  };

  phoenix = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.92";
    sshUser = "deepwatrcreatur";
    description = "Phoenix workstation";
    dhcpReservation = { macAddress = "24:8A:07:8D:66:86"; scope = "LAN"; };
    migrated = true;
    roles = [
      "remoteBuilderClient"
      "desktop"
    ];
  };

  pyrite = {
    kind = "darwin";
    system = "x86_64-darwin";
    addresses.ip = "10.10.11.162";
    sshUser = "deepwatrcreatur";
    # WHY: Mellanox ConnectX-4 Lx port 0 (10GBASE-SR); onboard Intel I225-V
    # (04:42:1a:ef:25:10) stays available as a 1G fallback.
    dhcpReservation = { macAddress = "98:03:9b:ad:4e:60"; scope = "LAN"; };
    description = "Pyrite macOS workstation (ASUS PRIME Z590-A)";
    # WHY: a clan darwin machine (modules/darwin-hosts.nix); macOS keeps its
    # own SSH host key, pinned in keys/legacy-hosts/pyrite-host-ed25519.pub.
    migrated = true;
  };

  phoenix-hp-m477 = {
    kind = "appliance";
    addresses.ip = "10.10.11.56";
    description = "HP PageWide Pro 477dn MFP printer/scanner";
    includeSsh = false;
    dhcpReservation = { macAddress = "10:62:e5:26:58:c2"; scope = "LAN"; };
  };

  podman = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.84";
    sshUser = "deepwatrcreatur";
    # WHY: plex.* is the DSM VM's Plex, through the router's Caddy
    # (modules/_nixos/router-primary-edge.nix); podman's Plex is reached by IP.
    description = "Podman container host (Incus container on quartz)";
    migrated = true;
    dhcpReservation = { macAddress = "BC:24:11:51:F9:5B"; scope = "LAN"; };
    roles = [
      "remoteBuilderClient"
      "lxc"
      "backup"
    ];
  };

  pve-rog = {
    kind = "proxmox";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.53";
    sshUser = "root";
    description = "Proxmox node - ROG laptop";
    migrated = true;
    # WHY: smartctlExporter: holds the SAS disks passed through to the DSM VM,
    # which sees them only as virtual disks (nch-489m).
    roles = [
      "remoteBuilderClient"
      "proxmoxNode"
      "smartctlExporter"
    ];
  };

  pve-strix = {
    kind = "proxmox";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.57";
    sshUser = "root";
    # WHY: wiped and reinstalled as bare-metal quartz on 2026-12-21
    # (nch-sny.76.5); quartz now holds this address. Kept for history.
    archived = true;
    description = "Retired Proxmox node (ASUS ROG Strix); hardware is now quartz";
  };

  quartz = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.ip = "10.10.11.57";
    sshUser = "deepwatrcreatur";
    description = "Bare-metal homeserver services and Incus host for router-backup (was pve-strix)";
    # WHY: took over homeserver's services (nch-sny.76.7); the RustDesk relay is
    # homeserver.<domain> and bookmarks use both names.
    aliases = [ "homeserver" "semaphore" ];
    # WHY: installed 2026-12-21 (nch-sny.76.5); docs/decisions/0008-quartz-router-vm.md
    migrated = true;
    # WHY: br-lan carries the 82599 port 0 MAC, so the reservation holds the
    # address pve-strix had.
    dhcpReservation = { macAddress = "90:e2:ba:6c:e0:48"; scope = "LAN"; };
    roles = [ "remoteBuilderClient" ];
  };

  router = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.sshHostname = "192.168.100.100";
    sshUser = "deepwatrcreatur";
    # WHY: retired 2026-12-09 (nch-m0m, ~/HANDOFF-hackintosh-amethyst.md):
    # the standby VRRP member, powered off and fenced; its hardware becomes
    # the macOS host amethyst. Kept for history; the gateway's DNS names
    # (router, dns, dhcp, firewall) now come from homelab.dns.gateway.
    archived = true;
    description = "Retired VRRP router (ASRock Z170 Gaming-ITX); hardware becomes amethyst";
    router = {
      mode = "vrrp";
      # Read on router 2026-11-25 (ip -br link, sysfs): the igc MACs are the
      # cards' own, not overrides.
      devices = {
        wan = {
          name = "enp6s17";
          mac = "02:76:c6:01:2a:b0";
        };
        lan = {
          name = "enp6s16";
          mac = "02:76:c6:01:2a:af";
        };
        management = {
          name = "ens18";
          mac = "d0:50:99:8c:5f:9b";
        };
      };
      lanAddress = "10.10.10.2/16";
      managementAddress = "192.168.100.100/24";
      # WHY: the modem's lease and /56 belong to this identity (its MAC is
      # this host's WAN NIC); elitedesk keeps presenting it.
      takeover = {
        wanMac = "02:76:c6:01:2a:b0";
        dhcpDuidRawData = "00:00:ab:11:05:d7:c4:8d:af:eb:0b:c9";
        dhcpIaid = 227970921; # 0x0d968f69
      };
      wanBandwidth = "2.5Gbit";
      vrrpPriority = 100;
    };
  };

  router-backup = {
    kind = "nixos";
    system = "x86_64-linux";
    addresses.sshHostname = "192.168.100.100";
    sshUser = "deepwatrcreatur";
    description = "Standby router: Incus VM on quartz with an I226 WAN port passed through";
    # WHY: installed 2026-12-21 as an Incus VM on quartz (nch-sny.76.5).
    migrated = true;
    router = {
      # WHY: paired VRRP backup member alongside elitedesk (nch-sny.76.6);
      # docs/router-vrrp.md.
      mode = "vrrp";
      # INVARIANT: the LAN and management MACs are the Incus NICs' hwaddr in
      # quartz's router-backup profile (modules/hosts/quartz.nix reads them
      # from here). The WAN is the passed-through I226 port, its own MAC.
      devices = {
        wan = {
          name = "wan0";
          mac = "02:76:c6:01:2a:b0";
        };
        lan = {
          name = "lan0";
          mac = "00:16:3e:76:0a:02";
        };
        management = {
          name = "mgmt0";
          mac = "00:16:3e:76:0a:03";
        };
      };
      # WHY: router's addresses and WAN identity; router is archived.
      lanAddress = "10.10.10.2/16";
      managementAddress = "192.168.100.100/24";
      takeover = {
        wanMac = "02:76:c6:01:2a:b0";
        dhcpDuidRawData = "00:00:ab:11:05:d7:c4:8d:af:eb:0b:c9";
        dhcpIaid = 227970921; # 0x0d968f69
      };
      wanBandwidth = "2.5Gbit";
      vrrpPriority = 100;
      # INVARIANT: every VRRP member lists the same labels (see elitedesk).
      ddnsServices = [ "@" "homelab" "authentik" "paperless" "scrypted" "status" ];
    };
    roles = [ "router" ];
  };

  router-bootstrap = {
    kind = "nixos";
    system = "x86_64-linux";
    sshUser = "deepwatrcreatur";
    description = "Minimal bootstrap output for router-class installs";
    includeSsh = false;
    migrated = true;
  };

  ruby = {
    kind = "nixos";
    system = "x86_64-linux";
    description = "Legacy remote-builder client name";
    includeSsh = false;
    archived = true;
    roles = [ "remoteBuilderClient" ];
  };

  sapphire = {
    kind = "nixos";
    system = "x86_64-linux";
    description = "Legacy remote-builder client name";
    includeSsh = false;
    archived = true;
    roles = [ "remoteBuilderClient" ];
  };
  scrypted-lxc = {
    kind = "other";
    addresses.ip = "10.10.11.85";
    sshUser = "root";
    description = "Dedicated Scrypted LXC container on pve-rog";
    roles = [ "lxc" ];
    dhcpReservation = { macAddress = "BC:24:11:18:16:BD"; scope = "LAN"; };
  };

  sw-main = {
    kind = "appliance";
    addresses.ip = "10.10.18.10";
    managementUrl = "http://10.10.18.10";
    description = "Core switch (HRUI LG510S-4T2XS, 4x 10G RJ45 / 2x SFP+)";
    includeSsh = false;
    dhcpReservation = { macAddress = "1c:2a:a3:1e:c3:51"; scope = "LAN"; };
  };

  sw-cisco-sg300-52p = {
    kind = "appliance";
    addresses.ip = "10.10.18.11";
    managementUrl = "http://10.10.18.11";
    description = "Cisco SG300-52P (52-port PoE, managed)";
    includeSsh = false;
    dhcpReservation = { macAddress = "00:08:32:53:9f:4e"; scope = "LAN"; };
    # WHY: old SSH server; RSA user keys only (docs/inventory.md#ssh-options).
    sshOptions = {
      IdentityFile = "~/.ssh/id_rsa_switches";
      PubkeyAcceptedAlgorithms = "+ssh-rsa";
      HostKeyAlgorithms = "+ssh-rsa";
      # GOTCHA: a stale master would outlive a switch reboot.
      ControlMaster = "no";
      KexAlgorithms = "+diffie-hellman-group-exchange-sha1";
    };
  };

  sw-dell-n1124t-on = {
    kind = "appliance";
    addresses.ip = "10.10.18.12";
    managementUrl = "http://10.10.18.12";
    description = "Dell N1124T-ON (24-port, managed)";
    includeSsh = false;
    dhcpReservation = { macAddress = "14:18:77:15:97:e8"; scope = "LAN"; };
  };

  sw-hp-2910al-48g-poe = {
    kind = "appliance";
    addresses.ip = "10.10.18.13";
    managementUrl = "http://10.10.18.13";
    description = "HP 2910al-48G-PoE (J9148A)";
    includeSsh = false;
    dhcpReservation = { macAddress = "f0:92:1c:cc:57:00"; scope = "LAN"; };
    sshUser = "admin";
    # WHY: old SSH server; RSA user keys only (docs/inventory.md#ssh-options).
    sshOptions = {
      IdentityFile = "~/.ssh/id_rsa_switches";
      PubkeyAcceptedAlgorithms = "+ssh-rsa";
      HostKeyAlgorithms = "+ssh-rsa";
      # GOTCHA: a stale master would outlive a switch reboot.
      ControlMaster = "no";
      KexAlgorithms = "+diffie-hellman-group14-sha1";
    };
  };

  sw-dell-powerconnect = {
    kind = "appliance";
    addresses.ip = "10.10.18.14";
    managementUrl = "http://10.10.18.14";
    description = "Dell PowerConnect (model unknown)";
    includeSsh = false;
    dhcpReservation = { macAddress = "d0:67:e5:ba:fb:68"; scope = "LAN"; };
  };

  # GOTCHA: its DHCP client keeps re-requesting a NAKed lease, so the switch
  # uses a static 10.10.18.15; the reservation only holds the address.
  sw-yuanley-ys100-0008ms = {
    kind = "appliance";
    addresses.ip = "10.10.18.15";
    managementUrl = "http://10.10.18.15";
    description = "YuanLey YS100-0008MS (8x 10G SFP+, managed)";
    includeSsh = false;
    dhcpReservation = { macAddress = "1a:4b:23:17:2e:b2"; scope = "LAN"; };
    sshUser = "admin";
    # WHY: offers only ssh-rsa/ssh-dss host keys (docs/inventory.md#ssh-options).
    sshOptions = {
      IdentityFile = "~/.ssh/id_rsa_switches";
      PubkeyAcceptedAlgorithms = "+ssh-rsa";
      HostKeyAlgorithms = "+ssh-rsa";
      # GOTCHA: a stale master would outlive a switch reboot.
      ControlMaster = "no";
    };
  };

  # WHY: behind HP 2910al port 43, it is the single path for AP22, AP11 and
  # the 418 doorbell; check it first when those drop off the LAN.
  sw-linksys-srw224p = {
    kind = "appliance";
    addresses.ip = "10.10.18.16";
    managementUrl = "http://10.10.18.16";
    description = "Linksys SRW224P v1.1 (24x 10/100 PoE + 2x 1G, managed)";
    includeSsh = false;
    dhcpReservation = { macAddress = "00:1c:10:5f:91:a0"; scope = "LAN"; };
  };

  switchbot-hub-mini = {
    kind = "appliance";
    addresses.ip = "10.10.18.32";
    description = "SwitchBot Hub Mini";
    includeSsh = false;
    dhcpReservation = { macAddress = "08:3a:8d:cf:5a:42"; scope = "LAN"; };
  };

  switchbot-hub-mini-matter = {
    kind = "appliance";
    addresses.ip = "10.10.18.33";
    description = "SwitchBot Hub Mini (Matter)";
    includeSsh = false;
    dhcpReservation = { macAddress = "24:58:7c:06:fc:ec"; scope = "LAN"; };
  };

  synology-dsm = {
    kind = "appliance";
    addresses.ip = "10.10.11.88";
    sshUser = "deepwatrcreatur";
    aliases = [ "dsm" ];
    # WHY: DNS gives synology.* to the router's Caddy (DSM web UI), so
    # `ssh synology` reached elitedesk; name the VM in SSH config only.
    sshAliases = [ "synology" ];
    description = "Synology DSM virtual machine on pve-rog";
    roles = [ "vm" ];
    dhcpReservation = { macAddress = "BC:24:11:53:D5:D0"; scope = "LAN"; };
  };

}
