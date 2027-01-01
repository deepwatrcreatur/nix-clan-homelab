# Loopyard's server as a user service. `loopyard server install` only knows
# launchd, so NixOS declares the same thing here.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.loopyard-server;
in
{
  options.services.loopyard-server = {
    enable = lib.mkEnableOption "the Loopyard server and its runner for this machine";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../_packages/loopyard.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ../_packages/loopyard.nix { }";
      description = "The loopyard package to run.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 4040;
      description = "Port of the web page. Loopyard also takes the next three.";
    };
    bind = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = ''
        Address to listen on. Anything but loopback is served over HTTPS with
        Loopyard's own certificate, and every visitor has to sign in.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    systemd.user.services.loopyard = {
      Unit = {
        Description = "Loopyard server";
        Documentation = [ "https://github.com/loopyard/loopyard" ];
      };
      Service = {
        ExecStart = lib.escapeShellArgs [
          (lib.getExe cfg.package)
          "server"
          "start"
          "--port"
          (toString cfg.port)
          "--bind"
          cfg.bind
        ];
        # WHY: agents use this PATH; claude and codex live in the npm folder.
        Environment = [
          "PATH=${
            lib.concatStringsSep ":" [
              "%h/.local/bin"
              "%h/.npm-global/bin"
              "/run/wrappers/bin"
              "/etc/profiles/per-user/%u/bin"
              "/run/current-system/sw/bin"
            ]
          }"
        ];
        # WHY: the runner and the agents are children that must outlive a
        # server restart, which every deploy of a new build causes.
        # `loopyard server stop --agents` ends them too.
        KillMode = "process";
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
