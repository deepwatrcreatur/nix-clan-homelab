# WHY: Base Podman container runtime and unprivileged LXC systemd suppressions
# for container hosts (nch-sny.15).
{ ... }:
{
  den.aspects.podman-base.nixos =
    { lib, ... }:
    {
      imports = [
        ../_nixos/container-stack.nix
      ];

      virtualisation.podman = {
        enable = true;
        dockerCompat = true;
        defaultNetwork.settings.dns_enabled = true;
        autoPrune.enable = true;
      };

      virtualisation.oci-containers.backend = "podman";

      # WHY: LXC systemd suppressions for units unavailable inside unprivileged containers,
      # plus systemd 254+ 243/CREDENTIALS workaround for networkd/resolved.
      systemd.suppressedSystemUnits = [
        "dev-mqueue.mount"
        "sys-kernel-debug.mount"
        "sys-fs-fuse-connections.mount"
      ];
      systemd.services.systemd-networkd.serviceConfig.LoadCredential = lib.mkForce [ "" ];
      systemd.services.systemd-networkd.serviceConfig.ImportCredential = lib.mkForce [ "" ];
      systemd.services.systemd-resolved.serviceConfig.LoadCredential = lib.mkForce [ "" ];
      systemd.services.systemd-resolved.serviceConfig.ImportCredential = lib.mkForce [ "" ];
    };
}
