# WHY: LAN-bound iperf3 server aspect for throughput and link diagnostics (docs/emerald-migration.md#part-2).
{ config, ... }:
let
  # Only picks the LAN interface to bind, so any LAN address does.
  probeAddress = config.homelab.hosts.emerald.addresses.ip;
in
{
  den.aspects.iperf3.nixos =
    { lib, pkgs, config, ... }:
    {
      options.host.services.iperf3 = {
        enable = lib.mkEnableOption "LAN-bound iperf3 server" // {
          default = true;
        };

        bindProbeAddress = lib.mkOption {
          type = lib.types.str;
          default = probeAddress;
          description = "Address used to discover the LAN source IP for iperf3 binding.";
        };
      };

      config = lib.mkIf config.host.services.iperf3.enable {
        networking.firewall.allowedTCPPorts = [ 5201 ];
        networking.firewall.allowedUDPPorts = [ 5201 ];

        systemd.services.iperf3 = {
          description = "iPerf3 Server";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          # WHY: network-online.target gives up after 30 s (nixos-base); never let
          # boot-time retries hit the start limit and leave iperf3 permanently
          # failed.
          unitConfig.StartLimitIntervalSec = 0;
          serviceConfig = {
            Type = "exec";
            Restart = "always";
            RestartSec = 2;
            ExecStart = pkgs.writeShellScript "iperf3-lan-server" ''
              set -euo pipefail

              # WHY: at boot the LAN route may not exist yet ("Network is
              # unreachable"); wait for it instead of failing and restarting.
              bind_ip=""
              for _ in {1..60}; do
                bind_ip="$(${pkgs.iproute2}/bin/ip -4 route get ${config.host.services.iperf3.bindProbeAddress} 2>/dev/null | ${pkgs.gawk}/bin/awk '{
                  for (i = 1; i <= NF; i++) {
                    if ($i == "src") {
                      print $(i + 1)
                      exit
                    }
                  }
                }')" || true
                [ -n "$bind_ip" ] && break
                sleep 2
              done

              if [ -z "$bind_ip" ]; then
                echo "Failed to determine LAN bind address for iperf3 after 120s" >&2
                exit 1
              fi

              exec ${pkgs.iperf3}/bin/iperf3 --server --bind "$bind_ip" --port 5201
            '';
          };
        };
      };
    };
}
