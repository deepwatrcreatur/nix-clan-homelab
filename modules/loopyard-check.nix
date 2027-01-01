# WHY: Loopyard hands a signed-in visitor a shell, so check that it stays off
# the LAN, and run the packaged server: Nix cannot see the libraries packed
# inside it, and a missing one only shows when it starts.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      emerald = config.flake.nixosConfigurations.emerald.config;
      home = emerald.home-manager.users.deepwatrcreatur;
      service = home.systemd.user.services.loopyard.Service;
      inherit (home.services.loopyard-server) package port;
      ports = lib.genList (n: port + n) 4;
      firewall = emerald.networking.firewall;
      inRange = p: r: p >= r.from && p <= r.to;
      hasLoopyard =
        name:
        let
          darwin = config.flake.darwinConfigurations.${name}.config;
        in
        lib.any (
          p: (p.pname or "") == "loopyard"
        ) darwin.home-manager.users.${darwin.system.primaryUser}.home.packages;
    in
    {
      checks.loopyard =
        assert emerald.users.users.deepwatrcreatur.linger;
        assert lib.all (p: lib.elem p firewall.interfaces.tailscale0.allowedTCPPorts) ports;
        assert firewall.enable && !(lib.elem "tailscale0" firewall.trustedInterfaces);
        assert lib.all (
          p:
          !(lib.elem p firewall.allowedTCPPorts) && !(lib.any (inRange p) firewall.allowedTCPPortRanges)
        ) ports;
        # WHY: agents must survive a server restart.
        assert service.KillMode == "process";
        assert hasLoopyard "pyrite" && !(hasLoopyard "amethyst");
        # Only one server: every other machine is a runner.
        assert lib.all (
          name:
          name == "emerald"
          || !(config.flake.nixosConfigurations.${name}.config.home-manager.users.deepwatrcreatur.services
            ? loopyard-server
          )
        ) [ "emerald" "phoenix" ];
        pkgs.runCommand "loopyard-check" { nativeBuildInputs = [ pkgs.curl ]; } ''
          export HOME="$TMPDIR/home" LANG=C.UTF-8
          mkdir -p "$HOME"
          ${lib.getExe package} server start --port ${toString port} --bind 0.0.0.0 > server.log 2>&1 &
          for _ in $(seq 60); do
            curl -sf -m 2 -o /dev/null http://127.0.0.1:${toString port}/ && break
            sleep 1
          done
          trap 'cat server.log' ERR
          # Each address a browser may try for localhost, and a new server
          # must send a visitor to the setup notice, not let them in.
          curl -s -m 5 -o /dev/null -w '%{http_code} %{redirect_url}\n' http://localhost:${toString port}/agents | tee local
          grep -q '^302 .*/welcome$' local
          for _ in $(seq 30); do
            grep -q 'linked (local)' server.log && break
            sleep 1
          done
          grep -q 'linked (local)' server.log
          ${lib.getExe package} server stop --agents
          touch "$out"
        '';
    };
}
