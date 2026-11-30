# WHY: Declare the NixCI safe worker private key as an emerald-only Clan var so
# the main flake manages secret encryption/delivery while keeping the private
# NorfairKing/nix-ci flake input isolated to ./nix-ci-worker. Also exposes a
# tiny read-only health endpoint on localhost (proxied via nginx) so Gatus on
# status.deepwatercreature.com immediately alerts if the worker unit stops or is
# omitted from a rebuild.
{ ... }:
{
  den.aspects.nix-ci-worker-secret.nixos =
    { pkgs, ... }:
    let
      unitName = "nix-ci-production-worker-emerald-worker-1.service";
      healthScript = pkgs.writeScript "nix-ci-worker-health" ''
        #!${pkgs.python3}/bin/python3
        import http.server
        import json
        import subprocess

        UNIT = "${unitName}"

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                res = subprocess.run(
                    ["${pkgs.systemd}/bin/systemctl", "is-active", "--quiet", UNIT],
                    check=False,
                )
                active = res.returncode == 0
                body = json.dumps({"unit": UNIT, "active": active}).encode()
                self.send_response(200 if active else 503)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, format, *args):
                return

        http.server.ThreadingHTTPServer(("127.0.0.1", 9199), Handler).serve_forever()
      '';
    in
    {
      # SECURITY: Scoped to emerald only; only the emerald machine key and admins
      # group can decrypt this worker authentication key.
      clan.core.vars.generators.nix-ci-worker = {
        files.worker-private-key = {
          owner = "root";
          mode = "0400";
        };

        prompts.worker-private-key = {
          description = "NixCI safe worker private key for emerald-worker-1";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/worker-private-key" "$out/worker-private-key"
        '';
      };

      systemd.services.nix-ci-worker-health = {
        description = "Read-only HTTP health probe for NixCI safe worker";
        after = [ "network.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          ExecStart = healthScript;
          Restart = "always";
          RestartSec = "5s";
          DynamicUser = true;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
        };
      };

      services.nginx.virtualHosts."ci.deepwatercreature.com".locations."= /health/nix-ci-worker" = {
        proxyPass = "http://127.0.0.1:9199";
      };
    };
}
