{ fnox, llm-agents }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  fnoxLib = import (fnox + "/lib/default.nix") { inherit lib pkgs; };
  agentPackages = llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  wrappedCommands = fnoxLib.defaultWrappedCommandSpecs {
    pkgs = pkgs // {
      inherit (agentPackages) claude-code gemini-cli;
    };
  };
  fnoxPackage = config.programs.fnox.package;
  credentialsDirectory = config.home.sessionVariables.WORKSTATION_CREDENTIALS_DIRECTORY or null;
  # SECURITY: claude-fnox hands over ANTHROPIC_API_KEY, so by default it runs the
  # read-only store build. Anything running as the user can replace the npm copy
  # that plain `claude` updates in place (docs/secrets.md).
  npmClaude = "${config.home.homeDirectory}/.npm-global/bin/claude";
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    ${lib.optionalString config.programs.fnox.claudeFromNpm npmFirst}
    exec ${lib.getExe' agentPackages.claude-code "claude"} "$@"
  '';
  npmFirst = ''
    if [ -x ${lib.escapeShellArg npmClaude} ]; then
    ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
      # WHY: Claude's Linux sandbox needs these; the llm-agents wrapper adds them.
      export PATH=${lib.makeBinPath [ pkgs.bubblewrap pkgs.socat ]}:"$PATH"
    ''}
      exec ${lib.escapeShellArg npmClaude} "$@"
    fi
  '';
  seedFiles = import ./fnox-seed-files.nix;
  seedSecretSources = lib.optionalAttrs (credentialsDirectory != null) (
    lib.mapAttrs (_: file: [ "${credentialsDirectory}/${file}" ]) seedFiles
  );
in
{
  imports = [ fnox.homeManagerModules.default ];
  options.programs.fnox.claudeFromNpm = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Let claude-fnox prefer the self-updating npm Claude over the pinned
      llm-agents build. Newer, but user-writable.
    '';
  };
  config.programs.fnox = {
    enable = true;
    # WHY: the operator may have a writable fnox config with other credentials.
    configRelativePath = lib.mkIf (credentialsDirectory != null) "fnox/clan-defaults.toml";
    package = pkgs.fnox or fnox.packages.${pkgs.stdenv.hostPlatform.system}.default;
    # WHY: each workstation encrypts its own fnox store to its SSH identity;
    # configured source files restore values after the recipient changes.
    recipients = [ ];
    sshIdentity.enable = true;
    # WHY: the helper reads GITHUB_TOKEN from this fnox store; enabling it
    # replaces other GitHub HTTPS helpers only on these credentialed homes.
    gitCredentialHelper.enable = true;
    inherit seedSecretSources;
    wrappedCommands = {
      gemini-fnox = wrappedCommands.gemini-fnox;
      claude-fnox = {
        command = claudeLauncher;
        binaryName = "claude";
        secrets = [
          {
            envVar = "ANTHROPIC_API_KEY";
            fnoxPath = "ANTHROPIC_API_KEY";
          }
        ];
      };
    };
  };
  config.home.packages = lib.mkIf config.programs.fnox.enable [
    (pkgs.callPackage ../../_packages/gh-fnox.nix { fnox = fnoxPackage; })
    (pkgs.callPackage ../../_packages/bw-fnox.nix { fnox = fnoxPackage; })
  ];
  config.xdg.configFile."nix/nix.conf".text = ''
    extra-experimental-features = nix-command flakes
  '';
}
