# UPSTREAM: Clan inventories machines. These are shared facts about a
# proxied endpoint consumed on other machines (docs/architecture.md).
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  fleet = config.homelab;
  backends = lib.filterAttrs (
    _: host: host.status == "migrated" && host.addresses.ip != null
  ) fleet.hosts;
  service = fleet.webServices.paperless;
in
{
  options.homelab.webServices.paperless = {
    label = mkOption {
      type = types.strMatching "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?";
      description = "Single DNS label served by the gateway.";
    };
    host = mkOption {
      type = types.enum (builtins.attrNames backends);
      description = "Inventory name of the machine running the Paperless host proxy.";
    };
    port = mkOption {
      type = types.ints.between 1 65535;
      description = "TCP port on the backend host, outside the container.";
    };
    fqdn = mkOption {
      type = types.str;
      readOnly = true;
      description = "Gateway virtual host name.";
    };
    url = mkOption {
      type = types.str;
      readOnly = true;
      description = "HTTPS URL for clients of the gateway.";
    };
    address = mkOption {
      type = types.str;
      readOnly = true;
      description = "Backend LAN address from the host inventory.";
    };
  };

  config.homelab.webServices.paperless = {
    label = "paperless";
    host = "podman";
    port = 18000;
    fqdn = "${service.label}.${fleet.domain}";
    url = "https://${service.fqdn}";
    address = backends.${service.host}.addresses.ip;
  };
}
