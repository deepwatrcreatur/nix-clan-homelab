# WHY: Roundtable discussion orchestrator aspect for vaglio (nch-sny.14) and
# homeserver (nch-sny.16), with shared Clan vars for SECRET_KEY_BASE and LLM/GitHub
# API tokens.
{ inputs, ... }:
{
  den.aspects.service-roundtable.nixos =
    { config, pkgs, ... }:
    let
      vars = config.clan.core.vars.generators.roundtable-secrets.files;
    in
    {
      imports = [ (import ../_nixos/roundtable.nix { inherit inputs; }) ];

      # SECURITY: Shared only among hosts that declare service-roundtable; routers
      # and workstations never receive these service credentials.
      clan.core.vars.generators.roundtable-secrets = {
        share = true;

        files.secret-key-base = { };
        files.github-token = { };
        files.anthropic-api-key = { };
        files.openai-api-key = { };
        files.gemini-api-key = { };
        files.deepseek-api-key = { };

        prompts.secret-key-base = {
          description = "Phoenix SECRET_KEY_BASE for Roundtable";
          type = "hidden";
        };
        prompts.github-token = {
          description = "GitHub PAT for Roundtable";
          type = "hidden";
        };
        prompts.anthropic-api-key = {
          description = "Anthropic API key for Roundtable";
          type = "hidden";
        };
        prompts.openai-api-key = {
          description = "OpenAI API key for Roundtable";
          type = "hidden";
        };
        prompts.gemini-api-key = {
          description = "Gemini API key for Roundtable";
          type = "hidden";
        };
        prompts.deepseek-api-key = {
          description = "DeepSeek API key for Roundtable";
          type = "hidden";
        };

        runtimeInputs = [ pkgs.coreutils ];
        script = ''
          cp "$prompts/secret-key-base" "$out/secret-key-base"
          cp "$prompts/github-token" "$out/github-token"
          cp "$prompts/anthropic-api-key" "$out/anthropic-api-key"
          cp "$prompts/openai-api-key" "$out/openai-api-key"
          cp "$prompts/gemini-api-key" "$out/gemini-api-key"
          cp "$prompts/deepseek-api-key" "$out/deepseek-api-key"
        '';
      };

      services.roundtable = {
        enable = true;
        secretKeyBaseFile = vars.secret-key-base.path;
        githubTokenFile = vars.github-token.path;
        anthropicApiKeyFile = vars.anthropic-api-key.path;
        openaiApiKeyFile = vars.openai-api-key.path;
        geminiApiKeyFile = vars.gemini-api-key.path;
        deepseekApiKeyFile = vars.deepseek-api-key.path;
        oidcIssuerUrl = "https://authentik.deepwatercreature.com/application/o/roundtable/";
        phoenixHost = "roundtable.deepwatercreature.com";
      };

      environment.systemPackages = [ pkgs.dolt ];
    };
}
