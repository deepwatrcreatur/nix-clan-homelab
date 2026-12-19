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
  # WHY: Claude Code updates itself through npm into ~/.npm-global (the prefix
  # user-workstation-developer.nix sets), and that copy is the plain `claude`
  # on PATH. claude-fnox runs the same copy so both commands share a version;
  # the llm-agents build stays as the fallback on a fresh home or after an
  # npm uninstall.
  npmClaude = "${config.home.homeDirectory}/.npm-global/bin/claude";
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [ -x ${lib.escapeShellArg npmClaude} ]; then
    ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
      # WHY: Claude's Linux sandbox needs these; the llm-agents wrapper adds them.
      export PATH=${lib.makeBinPath [ pkgs.bubblewrap pkgs.socat ]}:"$PATH"
    ''}
      exec ${lib.escapeShellArg npmClaude} "$@"
    fi
    exec ${lib.getExe' agentPackages.claude-code "claude"} "$@"
  '';
  seedFiles = import ./fnox-seed-files.nix;
  seedSecretSources = lib.optionalAttrs (credentialsDirectory != null) (
    lib.mapAttrs (_: file: [ "${credentialsDirectory}/${file}" ]) seedFiles
  );
in
{
  imports = [ fnox.homeManagerModules.default ];
  programs.fnox = {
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
  home.packages = lib.mkIf config.programs.fnox.enable [
    (pkgs.callPackage ../../_packages/gh-fnox.nix { fnox = fnoxPackage; })
    (pkgs.callPackage ../../_packages/bw-fnox.nix { fnox = fnoxPackage; })
  ];
  xdg.configFile."nix/nix.conf".text = ''
    extra-experimental-features = nix-command flakes
  '';
}
