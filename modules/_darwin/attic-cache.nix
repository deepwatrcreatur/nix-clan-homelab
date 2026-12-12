# emerald's attic cache (cache-local) for the Intel Macs: substitute from it,
# and push every path this Mac builds so the next Intel Mac can fetch it.
# WHY: emerald is x86_64-linux and cannot build darwin derivations, so the
# Macs build for themselves; sharing their outputs saves the rebuild on a
# reinstall or a second hackintosh (docs/intel-macs.md#binary-cache).
{ config, lib, pkgs, ... }:
let
  user = config.system.primaryUser;
  home = config.users.users.${user}.home;
  endpoint = "http://attic-cache:5001";
  # SECURITY: the push token never enters the store; the bootstrap playbook
  # writes it here with mode 0600 (docs/intel-macs.md#binary-cache).
  tokenFile = "${home}/.config/attic/push-token";
  pushAgent = pkgs.writeShellScript "attic-watch-store" ''
    if [ ! -s ${lib.escapeShellArg tokenFile} ]; then
      echo "attic-watch-store: no push token at ${tokenFile}; not pushing" >&2
      exit 0
    fi
    exec ${lib.getExe pkgs.attic-client} watch-store cache-local:cache-local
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
  };

  home-manager.users.${user} = {
    home.packages = [ pkgs.attic-client ];
    xdg.configFile."attic/config.toml".text = ''
      default-server = "cache-local"

      [servers.cache-local]
      endpoint = "${endpoint}"
      token-file = "${tokenFile}"
    '';
    # INVARIANT: exits 0 without a token, so launchd does not restart it;
    # after writing the token, `launchctl kickstart gui/$UID/org.nix-community.home.attic-watch-store`.
    launchd.agents.attic-watch-store = {
      enable = true;
      config = {
        ProgramArguments = [ "${pushAgent}" ];
        RunAtLoad = true;
        KeepAlive.SuccessfulExit = false;
        ThrottleInterval = 60;
        StandardErrorPath = "${home}/Library/Logs/attic-watch-store.log";
        StandardOutPath = "${home}/Library/Logs/attic-watch-store.log";
      };
    };
  };
}
