# WHY: Composable Den aspect wrapping the portable upstream
# agent-fleet-ops.nixosModules.control-plane (pgwire + jsonb placement ledger,
# Ed25519/iroh NodeId receipt schema, and periodic expired-lease reclamation)
# so any homelab or external NixOS host can act as the fleet control plane
# (docs/afo-ci-fleet.md, nch-p1gl).
{ inputs, ... }:
{
  den.aspects.afo-control-plane.nixos =
    { lib, ... }:
    {
      imports = [ inputs.agent-fleet-ops.nixosModules.control-plane ];

      services.afo-control-plane = {
        enable = lib.mkDefault true;
        databaseName = lib.mkDefault "afo_control";
        databaseUser = lib.mkDefault "afo";
        enablePostgresql = lib.mkDefault true;
        enableNodeAuth = lib.mkDefault true;
        reclaimInterval = lib.mkDefault "1min";
      };
    };
}
