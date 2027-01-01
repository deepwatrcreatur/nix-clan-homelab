# agent-fleet-ops CLI, shared skill symlinks, and global AFO.md rule pointers
# for Claude Code, Codex, and agy/Gemini (nch-qmj8).
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.agent-fleet-ops;
in
{
  options.programs.agent-fleet-ops = {
    enable = lib.mkEnableOption "agent-fleet-ops CLI, shared skill, and agent rule registration";
    package = lib.mkOption {
      type = lib.types.package;
      default = inputs.agent-fleet-ops.packages.${pkgs.stdenv.hostPlatform.system}.default;
      description = "The agent-fleet-ops package to install.";
    };
    registerPackage = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = pkgs.writers.writePython3Bin "agent-fleet-ops-register" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./agent-fleet-ops-register.py);
      description = "Script that links the shared skill and registers AFO.md alongside RTK.md.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    # WHY: run after rtkHooks so `rtk init` cannot overwrite @AFO.md or the
    # GEMINI.md AFO section on a host's first activation.
    home.activation.agentFleetOps = lib.hm.dag.entryAfter [ "rtkHooks" ] ''
      run ${lib.getExe cfg.registerPackage} ${cfg.package}
    '';
  };
}
