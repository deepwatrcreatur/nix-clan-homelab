# router-backup: the standby VRRP router, an Incus VM on quartz. Its WAN is
# an I226 port passed through from the host; LAN and management are virtio
# NICs on quartz's br-lan and br-sync.
# WHY: docs/decisions/0008-quartz-router-vm.md
{ den, ... }:
{
  den.aspects.router-backup = {
    # SECURITY: routers hold no cache credential and no outbound SSH keys
    # (docs/plan.md#routers); same includes as elitedesk.
    includes = [
      den.aspects.nixos-base
      den.aspects.console-password
      den.aspects.router-role
    ];
    nixos =
      { modulesPath, ... }:
      {
        imports = [
          ../../machines/router-backup/disko.nix
          # WHY: Incus VMs are QEMU guests; facter.json replaces this once
          # the VM is installed (nch-sny.76.5).
          (modulesPath + "/profiles/qemu-guest.nix")
        ];
        system.stateVersion = "26.05";
      };
  };
}
