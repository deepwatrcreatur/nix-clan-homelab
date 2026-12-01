# WHY: Host-side socat proxy helper forwarding a stable host port to a Podman
# bridge container's current IP, ported from unified's container-host-proxy.nix.
{ pkgs }:
{
  /**
    Build a systemd service definition that forwards a host TCP port to a
    Podman bridge-network container's current IP via `socat`.

    The service orders itself `after`, `wants`, and `partOf` the backing
    `containerService` unit so restarts of the container trigger a fresh IP
    lookup via `podman inspect` before re-establishing the listener.

    # Inputs

    `description`
    : Human-readable systemd unit description.

    `containerName`
    : Podman container name inspected for its bridge-network IP address.

    `containerService`
    : Optional backing systemd unit name (defaults to `"podman-${containerName}.service"`).

    `hostPort`
    : Host TCP port bound on `0.0.0.0` for LAN/reverse-proxy access.

    `containerPort`
    : Destination TCP port inside the container network namespace.
  */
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
