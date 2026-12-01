# WHY: Host-side socat proxy helper forwarding a stable host port to a Podman
# bridge container's current IP, ported from unified's container-host-proxy.nix.
{ pkgs }:
{
  mkService =
    {
      description,
      containerName,
      containerService ? "podman-${containerName}.service",
      hostPort,
      containerPort,
    }:
    let
      podman = "${pkgs.podman}/bin/podman";
      socat = "${pkgs.socat}/bin/socat";
      shell = "${pkgs.runtimeShell}";
    in
    {
      inherit description;
      after = [
        "network-online.target"
        containerService
      ];
      wants = [
        "network-online.target"
        containerService
      ];
      wantedBy = [ "multi-user.target" ];
      partOf = [ containerService ];
      serviceConfig = {
        Type = "simple";
        Restart = "always";
        RestartSec = 2;
        ExecStartPre = "${shell} -c 'for _ in $(seq 1 30); do target_ip=$(${podman} inspect ${containerName} --format \"{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}\" 2>/dev/null || true); if [ -n \"$${target_ip}\" ]; then exit 0; fi; sleep 1; done; echo \"${containerName} IP not available\" >&2; exit 1'";
        ExecStart = "${shell} -c 'set -eu; target_ip=$(${podman} inspect ${containerName} --format \"{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}\"); exec ${socat} TCP-LISTEN:${toString hostPort},reuseaddr,fork,bind=0.0.0.0 TCP:$${target_ip}:${toString containerPort}'";
      };
    };
}
