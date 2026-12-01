# WHY: RustDesk self-hosted ID/Signal (hbbs) and Relay (hbbr) server aspect for homeserver (nch-sny.16).
{ ... }:
{
  den.aspects.service-rustdesk-server.nixos =
    { pkgs, ... }:
    {
      users.users.rustdesk = {
        isSystemUser = true;
        group = "rustdesk";
        home = "/var/lib/rustdesk";
        createHome = true;
        homeMode = "0700";
      };
      users.groups.rustdesk = { };

      systemd.services.hbbs = {
        description = "RustDesk ID/Signal Server";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];

        serviceConfig = {
          Type = "simple";
          User = "rustdesk";
          Group = "rustdesk";
          StateDirectory = "rustdesk";
          WorkingDirectory = "/var/lib/rustdesk";
          # Advertise the client-reachable hostname and hbbr's default relay port (21117).
          ExecStart = "${pkgs.rustdesk-server}/bin/hbbs -r homeserver.deepwatercreature.com:21117";
          Restart = "on-failure";
          RestartSec = "5s";
        };
      };

      systemd.services.hbbr = {
        description = "RustDesk Relay Server";
        after = [
          "network-online.target"
          "hbbs.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];

        serviceConfig = {
          Type = "simple";
          User = "rustdesk";
          Group = "rustdesk";
          StateDirectory = "rustdesk";
          WorkingDirectory = "/var/lib/rustdesk";
          ExecStart = "${pkgs.rustdesk-server}/bin/hbbr";
          Restart = "on-failure";
          RestartSec = "5s";
          Environment = [
            "LIMIT_SPEED=1000Mb/s"
            "TOTAL_BANDWIDTH=10000Mb/s"
            "SINGLE_BANDWIDTH=1000Mb/s"
          ];
        };
      };

      networking.firewall.allowedTCPPorts = [
        21115
        21116
        21117
        21118
        21119
        5443
      ];
      networking.firewall.allowedUDPPorts = [ 21116 ];
    };
}
