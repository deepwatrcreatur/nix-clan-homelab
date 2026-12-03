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
  seedFiles = {
    ANTHROPIC_API_KEY = "anthropic-api-key";
    DEEPSEEK_API_KEY = "deepseek-api-key";
    GEMINI_API_KEY = "gemini-api-key";
    GITHUB_TOKEN = "github-token";
    GROK_API_KEY = "grok-api-key";
    OPENAI_API_KEY = "openai-api-key";
    OPENCODE_ZEN_API_KEY = "opencode-zen-api-key";
    OPENROUTER_API_KEY = "openrouter-api-key";
    Z_AI_API_KEY = "z-ai-api-key";
  };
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
        command = agentPackages.claude-code;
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
