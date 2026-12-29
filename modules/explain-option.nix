# `nix run .#explain -- <host> <option>`: which files set an option (nch-sny.133).
# UPSTREAM: nixpkgs' nixos-option always prints values, secrets included, and
# shows den aspects as `nixos@<aspect>` with no file.
# Inspired by HSVSphere's self.nix work: https://x.com/hsvsphere/status/2137936825217843354
{
  config,
  inputs,
  lib,
  options,
  self,
  ...
}:
let
  # { <aspect> = [ <file> ]; }
  aspectFiles = lib.zipAttrsWith (_: lib.unique) (
    map (definition: lib.mapAttrs (_: _: toString definition.file) definition.value) (
      builtins.filter (
        definition:
        # den defines every host's aspect once itself; name only our file.
        builtins.isAttrs definition.value && !lib.hasPrefix "${inputs.den}/" (toString definition.file)
      ) options.den.valueMeta.configuration.options.aspects.definitionsWithLocations
    )
  );

  sources = [
    {
      path = "${self.outPath}/";
      name = "";
    }
  ]
  ++ lib.mapAttrsToList (name: input: {
    path = "${input.outPath}/";
    name = "${name}: ";
  }) (removeAttrs inputs [ "self" ]);
  shorten = builtins.replaceStrings (map (
    source: builtins.unsafeDiscardStringContext source.path
  ) sources) (map (source: source.name) sources);

  relabel =
    file:
    let
      aspect = builtins.match "[a-zA-Z]+@([^ ,:/]+)(.*)" file;
      name = builtins.head aspect;
    in
    shorten (
      if aspect != null && aspectFiles ? ${name} then
        "${lib.concatStringsSep " or " aspectFiles.${name}} (aspect ${name})"
      else
        file
    );

  explainOptions = import ./_lib/explain-option.nix { inherit lib relabel; };
  machines = config.flake.nixosConfigurations // config.flake.darwinConfigurations;
in
{
  flake.lib.explain =
    {
      host,
      path,
      values ? false,
    }:
    if machines ? ${host} then
      explainOptions {
        inherit (machines.${host}) options;
        inherit path values;
      }
    else
      {
        ok = false;
        text = "Unknown host ${host}. Known hosts: ${lib.concatStringsSep ", " (builtins.attrNames machines)}";
      };

  perSystem =
    { config, pkgs, ... }:
    {
      packages.explain = pkgs.writeShellApplication {
        name = "explain";
        # GOTCHA: nix comes from the caller's PATH, as in flake-update.
        runtimeInputs = [ pkgs.jq ];
        text = ''
          usage() {
            printf 'Usage: explain [--values] <host> [<option>]\n' >&2
            printf 'Shows which files set an option. Run it from the flake root.\n' >&2
            exit 2
          }

          values=false
          args=()
          for arg in "$@"; do
            case "$arg" in
              --values) values=true ;;
              -*) usage ;;
              *) args+=("$arg") ;;
            esac
          done
          if [ "''${#args[@]}" -lt 1 ] || [ "''${#args[@]}" -gt 2 ]; then
            usage
          fi

          # A JSON string is a Nix string once ''${ is escaped.
          request="$(jq -n --arg host "''${args[0]}" --arg path "''${args[1]:-}" \
            --argjson values "$values" '{$host, $path, $values} | tojson | tojson' \
            | jq -r 'gsub("[$]"; "\\$")')"
          result="$("''${NIX:-nix}" eval --json --no-write-lock-file \
            --no-allow-import-from-derivation .#lib.explain \
            --apply "explain: explain (builtins.fromJSON $request)")"
          if [ "$(jq -r .ok <<<"$result")" = true ]; then
            jq -r .text <<<"$result"
          else
            jq -r '"explain: " + .text' <<<"$result" >&2
            exit 1
          fi
        '';
      };

      apps.explain = {
        type = "app";
        meta.description = "Show which files set a machine's option";
        program = lib.getExe config.packages.explain;
      };
    };
}
