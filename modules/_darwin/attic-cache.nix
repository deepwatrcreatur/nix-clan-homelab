# emerald's attic cache (cache-local) for the Intel Macs: substitute from it,
# and push every path this Mac builds so the next Intel Mac can fetch it.
# WHY: emerald is x86_64-linux and cannot build darwin derivations, so the
# Macs build for themselves; sharing their outputs saves the rebuild on a
# reinstall or a second hackintosh (docs/intel-macs.md#binary-cache).
{ config, lib, pkgs, ... }:
let
  user = config.system.primaryUser;
  # GOTCHA: not users.users.<user>.home; nix.settings reads this, and that
  # option depends on nix settings (infinite recursion).
  home = "/Users/${user}";
  endpoint = "http://attic-cache:5001";
  # SECURITY: the push token never enters the store; the bootstrap playbook
  # writes it here with mode 0600 (docs/intel-macs.md#binary-cache).
  tokenFile = "${home}/.config/attic/push-token";
  # WHY: nix-daemon runs this as root after each local build, with the new
  # paths in $OUT_PATHS. Root matters: macOS Local Network privacy blocks a
  # Nix-built binary running as the user from the LAN cache. `attic
  # watch-store` was tried first and never saw new store paths on macOS.
  # INVARIANT: always exit 0 and upload in the background; a failing or slow
  # post-build hook stalls every build on this Mac.
  pushHook = pkgs.writeShellScript "attic-post-build-push" ''
    [ -s ${lib.escapeShellArg tokenFile} ] || exit 0
    [ -n "''${OUT_PATHS:-}" ] || exit 0
    # shellcheck disable=SC2086
    HOME=${lib.escapeShellArg home} ${pkgs.coreutils}/bin/timeout 600 \
      ${lib.getExe pkgs.attic-client} push cache-local:cache-local $OUT_PATHS \
      >>/var/log/attic-post-build-push.log 2>&1 </dev/null &
    exit 0
  '';
in
{
  nix.settings = {
    # These merge with nix-darwin's cache.nixos.org entries. Lower priority
    # wins: cache.nixos.org is 40, cache-local 41.
    substituters = [ "${endpoint}/cache-local" ];
    # The key `GET /_api/v1/cache-config/cache-local` reports.
    trusted-public-keys = [ "cache-local:pTXNNDRUFiGxQZmx7SAN4Pl82mDrZcbVq7H5nyFXfM8=" ];
    # WHY: away from the LAN, a dead substituter must not stall every build.
    connect-timeout = 5;
    fallback = true;
    post-build-hook = "${pushHook}";
  };

  home-manager.users.${user} = {
    home.packages = [ pkgs.attic-client ];
    xdg.configFile."attic/config.toml".text = ''
      default-server = "cache-local"

      [servers.cache-local]
      endpoint = "${endpoint}"
      token-file = "${tokenFile}"
    '';
  };
}
