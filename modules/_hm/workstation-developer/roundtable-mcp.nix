# roundtable-mcp (agent-roundtable) for the local coding agents. t3code has no
# MCP settings of its own: it runs these CLIs, which read their own configs.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.roundtable-mcp;
in
{
  options.programs.roundtable-mcp = {
    enable = lib.mkEnableOption "roundtable-mcp and its registration in Claude Code, Codex, agy and OpenCode";
    package = lib.mkOption {
      type = lib.types.package;
      default = inputs.agent-roundtable.packages.${pkgs.stdenv.hostPlatform.system}.roundtable-mcp;
      description = "The roundtable-mcp package to register.";
    };
    registerPackage = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = pkgs.writers.writePython3Bin "roundtable-mcp-register" {
        libraries = [ pkgs.python3Packages.tomlkit ];
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./roundtable-mcp-register.py);
      description = "Script that adds the server to each client's config.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    home.activation.roundtableMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe cfg.registerPackage} ${lib.getExe cfg.package}
    '';
  };
}
