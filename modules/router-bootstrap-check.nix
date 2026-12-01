# WHY: Validate the router-bootstrap NixOS output builds with Limine, serial console,
# disko btrfs layout, and is excluded from fleet-status/fleet-deploy (includeSsh = false).
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      host = config.flake.nixosConfigurations.router-bootstrap.config;
    in
    {
      checks.router-bootstrap =
        assert host.boot.loader.limine.enable;
        assert !host.boot.loader.systemd-boot.enable;
        assert host.services.qemuGuest.enable;
        assert host.systemd.services."serial-getty@ttyS0".enable;
        assert host.disko.devices.disk ? main;
        assert !config.homelab.hosts.router-bootstrap.includeSsh;
        assert config.homelab.hosts.macminim4.archived;
        assert config.homelab.hosts.pve-rog.migrated;
        assert !(config.flake.clan.machines ? pve-rog);
        pkgs.runCommand "router-bootstrap" { } "touch $out";
    };
}
