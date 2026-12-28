{
  lan = {
    cidr = "10.10.0.0/16";
    prefixLength = 16;
    trusted = true;
  };
  management = {
    cidr = "192.168.100.0/24";
    prefixLength = 24;
    trusted = false;
  };
  # WHY: Tailscale CGNAT and ULA ranges; retained alongside NetBird as standby
  # break-glass and fallback for tsnet-only apps (ADR 0009).
  tailscale = {
    cidr = "100.64.0.0/10";
    prefixLength = 10;
    trusted = true;
  };
  tailscale6 = {
    cidr = "fd7a:115c:a1e0::/48";
    prefixLength = 48;
    trusted = true;
  };
  # WHY: reserved RFC 1918 prefix for self-hosted NetBird (ADR 0009, nch-sny.122.2),
  # strictly disjoint from LAN (10.10.0.0/16), management (192.168.100.0/24),
  # Tailscale (100.64.0.0/10), and container bridges (10.88.0.0/16, 172.16.0.0/12).
  # Stays trusted = false until NetBird is deployed so Caddy does not admit it early.
  netbird = {
    cidr = "10.100.0.0/16";
    prefixLength = 16;
    trusted = false;
  };
}
