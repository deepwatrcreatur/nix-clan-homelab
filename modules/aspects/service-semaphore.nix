# WHY: Semaphore Ansible UI aspect for homeserver (nch-sny.16).
{ inputs, ... }:
{
  den.aspects.service-semaphore.nixos = {
    imports = [
      inputs.nix-semaphore.nixosModules.default
    ];

    services.semaphore = {
      enable = true;
      openFirewall = true;
      host = "http://homeserver:3000";
    };
  };
}
