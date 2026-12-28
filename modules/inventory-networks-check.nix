# Verify homelab.networks CIDRs are valid, strictly disjoint (including against
# common host container bridges), and wired cleanly into Caddy's @trusted matcher
# (ADR 0009, nch-sny.122.1).
{ config, lib, ... }:
let
  fleet = config.homelab;
  networksJson = builtins.toJSON fleet.networks;
  trustedRemoteIpsJson = builtins.toJSON fleet.trustedRemoteIps;
  expectedTrustedLine = "@trusted remote_ip ${lib.concatStringsSep " " fleet.trustedRemoteIps}";
  elitedeskCaddy = config.flake.nixosConfigurations.elitedesk.config.services.caddy.virtualHosts;
  ciConfig = elitedeskCaddy."ci.${fleet.domain}".extraConfig or "";
  synologyConfig = elitedeskCaddy."synology.${fleet.domain}".extraConfig or "";
  statusConfig = elitedeskCaddy."status.${fleet.domain}".extraConfig or "";
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.inventory-networks =
        assert lib.assertMsg (lib.hasInfix expectedTrustedLine ciConfig)
          "elitedesk ci Caddy vhost does not use homelab.trustedRemoteIps";
        assert lib.assertMsg (lib.hasInfix expectedTrustedLine synologyConfig)
          "elitedesk synology Caddy vhost does not use homelab.trustedRemoteIps";
        assert lib.assertMsg (lib.hasInfix "remote_ip ${lib.concatStringsSep " " fleet.trustedRemoteIps}" statusConfig)
          "elitedesk status Authentik vhost does not use homelab.trustedRemoteIps";
        # INVARIANT: untrusted/reserved networks (management, netbird while inactive)
        # must not leak into Caddy's @trusted matcher.
        assert lib.assertMsg (!(lib.hasInfix fleet.networks.management.cidr synologyConfig))
          "management CIDR leaked into Caddy @trusted matcher";
        assert lib.assertMsg (fleet.networks.netbird.trusted || !(lib.hasInfix fleet.networks.netbird.cidr synologyConfig))
          "inactive netbird CIDR leaked into Caddy @trusted matcher";
        pkgs.runCommand "inventory-networks-check"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            networks = networksJson;
            trustedRemoteIps = trustedRemoteIpsJson;
          }
          ''
            python3 - <<'PY'
            import ipaddress
            import json
            import os

            networks = json.loads(os.environ["networks"])
            trusted_ips = json.loads(os.environ["trustedRemoteIps"])

            parsed = {}
            for name, cfg in networks.items():
                net = ipaddress.ip_network(cfg["cidr"], strict=True)
                assert net.prefixlen == cfg["prefixLength"], (
                    f"{name}: prefixLength {cfg['prefixLength']} != {net.prefixlen}"
                )
                parsed[name] = net

            # Pairwise disjointness across all declared fleet & overlay networks.
            names = sorted(parsed)
            for i, a in enumerate(names):
                for b in names[i + 1 :]:
                    if parsed[a].version == parsed[b].version:
                        assert not parsed[a].overlaps(parsed[b]), (
                            f"networks overlap: {a} ({parsed[a]}) and {b} ({parsed[b]})"
                        )

            # Disjointness against common host container bridge ranges.
            reserved_bridges = {
                "podman-default": ipaddress.ip_network("10.88.0.0/16"),
                "docker-rfc1918": ipaddress.ip_network("172.16.0.0/12"),
            }
            for name, net in parsed.items():
                if net.version == 4:
                    for bname, bnet in reserved_bridges.items():
                        assert not net.overlaps(bnet), (
                            f"network {name} ({net}) overlaps container range {bname} ({bnet})"
                        )

            # Verify trustedRemoteIps matches trusted networks + loopback exactly.
            expected = []
            if "lan" in networks and networks["lan"]["trusted"]:
                expected.append(networks["lan"]["cidr"])
            for name in sorted(n for n in networks if n != "lan" and networks[n]["trusted"]):
                expected.append(networks[name]["cidr"])
            expected.extend(["127.0.0.1", "::1"])
            assert trusted_ips == expected, f"trustedRemoteIps {trusted_ips} != {expected}"
            PY
            touch "$out"
          '';
    };
}
