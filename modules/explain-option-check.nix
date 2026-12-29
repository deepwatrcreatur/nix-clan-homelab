# Which-file-set-this answers and secret hiding for `nix run .#explain`.
{ self, lib, ... }:
let
  explain = import ./_lib/explain-option.nix { inherit lib; };
  inherit (lib) mkOption types;
  decoy = "must-stay-hidden";
  fixture = lib.evalModules {
    modules = [
      {
        _file = "schema.nix";
        options.demo = {
          plain = mkOption { type = types.str; };
          shared = mkOption { type = types.listOf types.str; };
          forced = mkOption { type = types.str; };
          defaulted = mkOption {
            type = types.int;
            default = 7;
          };
          unset = mkOption { type = types.str; };
          adminPassword = mkOption { type = types.str; };
          matrix = mkOption { type = types.attrsOf (types.attrsOf types.str); };
          settings = mkOption { type = types.attrsOf types.anything; };
          sites = mkOption {
            type = types.attrsOf (types.submodule { options.port = mkOption { type = types.port; }; });
          };
        };
      }
      {
        _file = "a.nix";
        demo = {
          plain = "hello";
          shared = [ "a" ];
          forced = "lost";
          adminPassword = decoy;
          settings = lib.mkIf true {
            colour = "blue";
            contested = "lost";
            disabled = lib.mkIf false "off";
            apiToken = decoy;
            command = "run --password=${decoy}";
            url = "https://user:${decoy}@example.test";
          };
          matrix.a.b = "wanted";
          sites."a.example".port = 80;
        };
      }
      {
        _file = "b.nix";
        demo = {
          shared = [ "b" ];
          forced = lib.mkForce "won";
          matrix.b.c = "other";
          settings.size = 3;
          settings.contested = lib.mkForce "won";
        };
      }
    ];
  };
  ask =
    values: path:
    explain {
      inherit (fixture) options;
      inherit path values;
    };
  where = ask false;
  full = ask true;
  has = needle: answer: lib.hasInfix needle answer.text;
  lacks = needle: answer: !(has needle answer);
in
{
  perSystem =
    { config, pkgs, ... }:
    {
      checks.explain-option =
        # One file, two files, and a mkForce that wins.
        assert has "a.nix" (where "demo.plain") && lacks "b.nix" (where "demo.plain");
        assert has "a.nix" (where "demo.shared") && has "b.nix" (where "demo.shared");
        assert has "(mkForce):\n  b.nix" (where "demo.forced") && lacks "a.nix" (where "demo.forced");
        assert has "the option's default" (where "demo.defaulted");
        assert (where "demo.unset").ok && has "Not set" (where "demo.unset");

        # Quoted names, submodule options, and keys inside a value.
        assert has "Type: 16 bit" (where ''demo.sites."a.example".port'');
        assert has "a.nix" (where "demo.settings.colour") && lacks "b.nix" (where "demo.settings.colour");
        assert has "a.nix" (full "demo.matrix.a.b") && has "wanted" (full "demo.matrix.a.b");
        assert lacks "b.nix" (full "demo.matrix.a.b") && !(where "demo.matrix.a.c").ok;
        assert has "b.nix" (where "demo.settings.contested");
        assert lacks "a.nix" (where "demo.settings.contested");
        assert !(where "demo.settings.missing").ok && !(where "demo.settings.disabled").ok;
        assert !(where "demo.nope").ok && has "no option named nope" (where "demo.nope");
        assert has "plain" (where "demo");

        # Values only on request, and never a secret.
        assert lacks "hello" (where "demo.plain") && has "\"hello\"" (full "demo.plain");
        assert has "blue" (full "demo.settings");
        assert lib.all (path: has "<hidden" (full path) && lacks decoy (full path)) [
          "demo.adminPassword"
          "demo.settings"
          "demo.settings.apiToken"
          "demo.settings.command"
          "demo.settings.url"
        ];

        # On a real machine, den's `nixos@<aspect>` label becomes a file.
        assert
          !(self.lib.explain {
            host = "missing";
            path = "";
          }).ok;
        assert has "modules/aspects/router-role.nix" (
          self.lib.explain {
            host = "elitedesk";
            path = "services.router-dashboard.topology.nodes";
          }
        );
        pkgs.runCommand "explain-option-check" { explain = lib.getExe config.packages.explain; } ''
          printf '#!%s\nprintf "%%s\\n" "$@" > args\necho "$ANSWER"\n' ${pkgs.runtimeShell} > nix
          chmod +x nix
          export NIX="$PWD/nix"

          test "$(ANSWER='{"ok":true,"text":"found"}' "$explain" host 'a."b.c".''${d}')" = found
          grep -qF -- --no-allow-import-from-derivation args
          grep -qF '\"values\":false' args
          grep -qF '\''${d}' args

          ANSWER='{"ok":true,"text":"found"}' "$explain" --values host a > /dev/null
          grep -qF '\"values\":true' args

          if ANSWER='{"ok":false,"text":"no such"}' "$explain" host a 2> err; then exit 1; fi
          grep -qx 'explain: no such' err
          if "$explain" 2> /dev/null; then exit 1; fi
          if "$explain" --unknown host 2> /dev/null; then exit 1; fi
          touch $out
        '';
    };
}
