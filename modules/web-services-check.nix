{
  config,
  options,
  lib,
  ...
}:
let
  fleet = config.homelab;
  endpoint = fleet.webServices.paperless;
  schema = options.homelab.webServices.paperless;
  machines = config.flake.nixosConfigurations;
  quartz = machines.quartz.config.services;
  backend = machines.${endpoint.host}.config;
  listener = backend.systemd.services.paperless-host-proxy.serviceConfig.ExecStart;
  probes = builtins.filter (probe: probe.name == endpoint.label) quartz.gatus.settings.endpoints;
  cards = lib.concatMap (group: group."Core Applications" or [ ]) quartz.homepage-dashboard.services;
  paperlessCards = builtins.filter (card: card ? "Paperless-ngx") cards;
  routerMatches =
    name:
    let
      services = machines.${name}.config.services;
      records = services.router.dnsZones.${fleet.domain}.staticHosts;
      route = services.caddy.virtualHosts.${endpoint.fqdn}.extraConfig;
    in
    lib.count (alias: alias == endpoint.label) records.${fleet.dns.gateway.name}.aliases == 1
    && lib.elem "reverse_proxy ${endpoint.address}:${toString endpoint.port}" (
      map lib.trim (lib.splitString "\n" route)
    );
in
{
  perSystem = { pkgs, ... }: {
    checks.paperless-web-inventory =
      assert !(schema.label.type.check "invalid.name");
      assert !(schema.host.type.check "missing-host");
      assert !(schema.port.type.check 0 || schema.port.type.check 65536);
      assert endpoint.url == "https://paperless.${fleet.domain}";
      assert endpoint.address == fleet.hosts.podman.addresses.ip;
      assert endpoint.port == 18000;
      assert lib.all routerMatches [
        "elitedesk"
        "router-backup"
      ];
      assert lib.hasInfix "TCP-LISTEN:${toString endpoint.port}," listener;
      assert lib.elem endpoint.port backend.services.containerStacks.paperless.firewall.allowedTCPPorts;
      assert
        backend.virtualisation.oci-containers.containers.paperless-ngx.environment.PAPERLESS_URL
        == endpoint.url;
      assert
        probes == [
          {
            name = endpoint.label;
            url = endpoint.url;
            group = "Public Services Ingress";
            interval = "60s";
            conditions = [ "[STATUS] < 500" ];
          }
        ];
      assert builtins.length paperlessCards == 1;
      assert
        (builtins.head paperlessCards)."Paperless-ngx" == {
          href = endpoint.url;
          ping = endpoint.address;
          icon = "paperless-ngx.png";
          description = "Document archiving system";
        };
      pkgs.runCommand "paperless-web-inventory" { } "touch $out";
  };
}
