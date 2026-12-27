# WHY: Automated fleet health and reachability dashboard (Gatus) generated directly
# from Clan's homelab inventory (config.homelab.hosts) for homeserver (nch-sny.16).
{ config, lib, ... }:
let
  domain = config.homelab.domain;
  hosts = config.homelab.hosts;

  classifyHost =
    name: host:
    if lib.hasPrefix "pve-" name then
      "Hypervisors (Proxmox)"
    else if name == "elitedesk" then
      "Core Routing & Firewalls"
    else if lib.hasPrefix "sw-" name || lib.hasPrefix "ap-" name || lib.hasInfix "airport" name then
      "Network Equipment"
    else if name == "emerald" then
      "Baremetal Servers"
    else if lib.elem name [ "phoenix" "framework" "lattitude" ] then
      "Workstations"
    else if
      lib.elem name [ "418" "420" ]
      || lib.hasInfix "printer" (host.description or "")
      || lib.hasInfix "doorbell" (host.description or "")
      || lib.hasInfix "hp-m477" name
    then
      "IoT & Peripherals"
    else
      "Containers & Virtual Machines";

  getHostIp =
    host:
    let
      ip = host.addresses.ip or null;
      sshHost = host.addresses.sshHostname or null;
    in
    if ip != null then
      ip
    else if sshHost != null && builtins.match "^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+$" sshHost != null then
      sshHost
    else
      null;

  hostPingEndpoints = lib.mapAttrsToList (name: host: {
    name = "${name} (${getHostIp host})";
    group = "Hosts: ${classifyHost name host}";
    url = "icmp://${getHostIp host}";
    interval = "30s";
    conditions = [ "[CONNECTED] == true" ];
  # WHY: a candidate is not installed yet (quartz and router-backup run
  # other systems until nch-sny.76.5), so a ping says nothing about it.
  }) (lib.filterAttrs (_: host: !(host.archived or false) && host.status != "candidate" && getHostIp host != null) hosts);

  # WHY: the gateway is no host's own address (the VRRP MASTER holds it), so
  # no inventory entry pings it since router was archived (nch-m0m.1).
  gatewayPingEndpoint = {
    name = "gateway (${config.homelab.gateway})";
    group = "Hosts: Core Routing & Firewalls";
    url = "icmp://${config.homelab.gateway}";
    interval = "30s";
    conditions = [ "[CONNECTED] == true" ];
  };

  # Public ingress services (excluding "status" to avoid recursive checks through Caddy).
  publicServiceEndpoints = map (svc: {
    name = svc;
    group = "Public Services Ingress";
    url = "https://${svc}.${domain}";
    interval = "60s";
    conditions = [ "[STATUS] < 500" ];
  }) ([
    "authentik"
    "grafana"
    "home-assistant"
    "homelab"
    "nightscout"
    config.homelab.webServices.paperless.label
    "scrypted"
  ]
  ++ lib.optional config.homelab.pangolin.enable "pangolin");

  internalAdminEndpoints = map (svc: {
    name = svc;
    group = "Internal Admin Services";
    url = "https://${svc}.${domain}";
    interval = "60s";
    conditions = [ "[STATUS] < 500" ];
  }) [
    "ci"
    "dashboard"
    "evebox"
    "graylog"
    "netalertx"
    "netdata"
    "plex"
    "prometheus"
    "synology"
    "technitium"
  ];

  # WHY: checked directly, as neither is behind Caddy. Observatory reads a
  # snapshot of Attic's database, so it stays up when the cache itself is down.
  binaryCacheEndpoints =
    lib.mapAttrsToList
      (name: url: {
        inherit name url;
        group = "Nix Binary Cache";
        interval = "60s";
        conditions = [ "[STATUS] == 200" ];
      })
      {
        attic-cache = "http://attic-cache.${domain}:5001/cache-local/nix-cache-info";
        attic-observatory = "http://attic-cache.${domain}:8082";
      };
in
{
  den.aspects.service-gatus.nixos = {
    services.gatus = {
      enable = true;
      openFirewall = true;
      settings = {
        web = {
          address = "0.0.0.0";
          port = 8085;
        };
        ui = {
          title = "Fleet Status | Deepwater Creature";
          header = "Deepwater Homelab Fleet Status";
          description = "Automated health and reachability checks generated from repository inventory";
          default-sort-by = "group";
        };
        endpoints =
          [ gatewayPingEndpoint ]
          ++ hostPingEndpoints
          ++ publicServiceEndpoints
          ++ internalAdminEndpoints
          ++ binaryCacheEndpoints;
      };
    };

    # WHY: Inside an unprivileged Proxmox LXC container, DynamicUser=true prevents
    # opening raw ICMP sockets. Running as root in the container user namespace retains
    # raw socket capabilities for ICMP ping checks.
    systemd.services.gatus.serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = lib.mkForce "root";
      Group = lib.mkForce "root";
    };
  };
}
