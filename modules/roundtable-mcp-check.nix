# Registers roundtable-mcp in sample agent configs and checks that nothing else
# in them changes (modules/_hm/workstation-developer/roundtable-mcp.nix).
{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      home = config.flake.nixosConfigurations.phoenix.config.home-manager.users.deepwatrcreatur;
      cfg = home.programs.roundtable-mcp;
    in
    {
      checks.roundtable-mcp =
        assert cfg.enable;
        pkgs.runCommand "roundtable-mcp"
          {
            nativeBuildInputs = [
              cfg.registerPackage
              pkgs.jq
            ];
          }
          ''
            export HOME=$PWD/home
            mkdir -p $HOME/.codex $HOME/.gemini/config
            echo '{"numStartups": 7, "mcpServers": {"other": {"command": "x"}}}' > $HOME/.claude.json
            chmod 600 $HOME/.claude.json
            printf '# mine\nmodel = "m"\n\n[mcp_servers.other]\ncommand = "x"\n' > $HOME/.codex/config.toml
            touch $HOME/.gemini/config/mcp_config.json # agy leaves it empty

            roundtable-mcp-register /old
            roundtable-mcp-register /new
            jq -e '.numStartups == 7 and .mcpServers.other.command == "x" and .mcpServers.roundtable.command == "/new"' $HOME/.claude.json
            test "$(stat -c %a $HOME/.claude.json)" = 600
            grep -qx '# mine' $HOME/.codex/config.toml
            test "$(grep -c '^\[mcp_servers' $HOME/.codex/config.toml)" = 2
            grep -qx 'command = "/new"' $HOME/.codex/config.toml
            jq -e '.mcpServers.roundtable.command == "/new"' $HOME/.gemini/config/mcp_config.json
            jq -e '.mcp.roundtable.command == ["/new"]' $HOME/.config/opencode/opencode.json

            # Unchanged configs are not rewritten; a broken one is left alone.
            touch -d @0 $HOME/.claude.json
            echo '{broken' > $HOME/.gemini/config/mcp_config.json
            roundtable-mcp-register /new 2> err
            test "$(stat -c %Y $HOME/.claude.json)" = 0
            grep -q 'not registered in .*mcp_config.json' err
            test "$(cat $HOME/.gemini/config/mcp_config.json)" = '{broken'

            test -x ${pkgs.lib.getExe cfg.package}
            touch $out
          '';
    };
}
