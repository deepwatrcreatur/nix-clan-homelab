# WHY: clan-core disables wait-online; nixos-base turns it back on for
# non-router hosts so network-online.target means "routable IPv4". Assert that
# every host gets the wait-online of the stack that manages its links, and that
# routers keep router-role's own settings (docs/architecture.md, nch-qw9).
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      hosts = config.flake.nixosConfigurations;
      # WHY: hosts whose switch port forwards late (spanning tree without a
      # fast-start edge port) get a longer wait; see their host modules.
      slowLinkTimeouts = {
        quartz = 90;
      };
      problems = lib.concatLists (
        lib.mapAttrsToList (
          name: host:
          let
            c = host.config;
            networkd = c.systemd.network.wait-online;
            nm = c.systemd.services.NetworkManager-wait-online.enable;
            isRouter = host.options ? routerRole;
            usesNM = c.networking.networkmanager.enable;
            expect = cond: msg: lib.optional (!cond) "${name}: ${msg}";
          in
          if isRouter then
            expect (networkd.enable && !networkd.anyInterface) "router lost router-role's wait-online"
          else if usesNM then
            expect nm "NetworkManager-wait-online is disabled"
            ++ expect (
              (c.systemd.services.NetworkManager-wait-online.environment.NM_ONLINE_TIMEOUT or null) == "30"
            ) "NetworkManager-wait-online timeout is not 30 s"
            ++ expect (!networkd.enable) "networkd wait-online enabled on a NetworkManager host"
          else
            expect networkd.enable "systemd-networkd-wait-online is disabled"
            ++ expect networkd.anyInterface "wait-online waits for every link, not any"
            ++ expect (lib.elem "--ipv4" networkd.extraArgs) "wait-online does not wait for IPv4"
            ++ expect (lib.elem "--operational-state=routable" networkd.extraArgs) "wait-online does not wait for a routable address"
            ++ expect (networkd.timeout == (slowLinkTimeouts.${name} or 30)) "wait-online timeout is not ${toString (slowLinkTimeouts.${name} or 30)} s"
            ++ expect (!nm) "NetworkManager-wait-online enabled without NetworkManager"
        ) hosts
      );
    in
    {
      checks.wait-online =
        assert lib.assertMsg (problems == [ ]) (lib.concatStringsSep "\n" problems);
        pkgs.runCommand "wait-online" { } "touch $out";
    };
}
