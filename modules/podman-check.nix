# WHY: Validate the podman Clan candidate (nch-sny.15) evaluates with LXC core,
# systemd-networkd DHCP, Podman OCI backend, all 8 container stacks, host proxies,
# and Clan var secret wiring.
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.podman.config;
      containers = host.virtualisation.oci-containers.containers;
      generators = host.clan.core.vars.generators;
    in
    {
      checks.podman-candidate =
        assert !host.zramSwap.enable;
        assert !host.nix.settings.sandbox;
        assert host.systemd.network.enable;
        assert host.virtualisation.podman.enable;
        assert host.virtualisation.oci-containers.backend == "podman";
        assert containers ? plex;
        assert containers ? paperless-ngx;
        assert containers ? paperless-db;
        assert containers ? paperless-redis;
        assert containers ? nightscout;
        assert containers ? nightscout-mongo;
        assert containers ? librelinkup-bridge;
        assert containers ? scrypted;
        assert containers ? homeassistant;
        assert containers ? netalertx;
        assert containers ? graylog;
        assert containers ? opensearch;
        assert containers ? mongodb;
        assert generators ? paperless-secrets;
        assert generators ? nightscout-secrets;
        assert generators ? librelinkup-secrets;
        assert generators ? graylog-secrets;
        # paperless-ngx gets secret-key + db-password + authentik-oidc (3); DB/Redis get 2.
        assert builtins.length containers.paperless-ngx.environmentFiles == 3;
        assert builtins.length containers.paperless-db.environmentFiles == 2;
        assert builtins.length containers.paperless-redis.environmentFiles == 2;
        assert builtins.length containers.nightscout.environmentFiles == 1;
        assert builtins.length containers.librelinkup-bridge.environmentFiles == 1;
        assert builtins.length containers.graylog.environmentFiles == 1;
        assert host.systemd.services ? paperless-host-proxy;
        assert host.systemd.services ? nightscout-host-proxy;
        assert builtins.elem "/var/lib/graylog/journal:/usr/share/graylog/data/journal" containers.graylog.volumes;
        assert containers.graylog.environment.GRAYLOG_MESSAGE_JOURNAL_DIR == "/usr/share/graylog/data/journal";
        # nch-1gm: the image ignores /app mounts and env SCAN_SUBNETS.
        assert builtins.elem "/var/lib/netalertx/config:/data/config" containers.netalertx.volumes;
        assert builtins.elem "/var/lib/netalertx/db:/data/db" containers.netalertx.volumes;
        assert (builtins.fromJSON containers.netalertx.environment.APP_CONF_OVERRIDE).SCAN_SUBNETS
          == "['10.10.11.0/24 --interface=eth0']";
        assert builtins.elem "podman" host.users.users.deepwatrcreatur.extraGroups;
        pkgs.runCommand "podman-candidate" { } "touch $out";
    };
}
