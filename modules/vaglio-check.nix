# WHY: Validate the vaglio Clan candidate (nch-sny.14) evaluates with LXC core,
# systemd-networkd DHCP, and Roundtable credentials wired through Clan vars.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      vaglio = config.flake.nixosConfigurations.vaglio.config;
      creds = vaglio.systemd.services.roundtable.serviceConfig.LoadCredential;
    in
    {
      checks.vaglio-candidate =
        assert !vaglio.zramSwap.enable;
        assert !vaglio.nix.settings.sandbox;
        assert vaglio.systemd.network.enable;
        assert vaglio.services.roundtable.enable;
        assert lib.any (lib.hasPrefix "secret_key_base:") creds;
        assert lib.any (lib.hasPrefix "anthropic_api_key:") creds;
        assert lib.any (lib.hasPrefix "github_token:") creds;
        pkgs.runCommand "vaglio-candidate" { } "touch $out";
    };
}
