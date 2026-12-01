# WHY: Standard systemd-networkd DHCP configuration for Proxmox LXC guests
# (vaglio, podman, homeserver, authentik-host), ported from unified's
# homeserver-networking aspect.
{ ... }:
{
  den.aspects.lxc-networking.nixos = {
    networking.useNetworkd = true;
    networking.useDHCP = true;
    networking.useHostResolvConf = false;

    systemd.network = {
      enable = true;
      networks."10-eth0" = {
        matchConfig.Name = "eth0";
        networkConfig = {
          DHCP = "yes";
          IPv6AcceptRA = true;
        };
        dhcpV4Config = {
          UseDNS = true;
          UseDomains = true;
          ClientIdentifier = "mac";
        };
        ipv6AcceptRAConfig.UseDNS = false;
        linkConfig.RequiredForOnline = "routable";
      };
    };

    services.resolved.enable = true;
  };
}
