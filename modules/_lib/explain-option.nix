# Says which files set a NixOS, nix-darwin or Home Manager option.
# Returns { ok; text; } so that the caller can print a short error, not a trace.
{
  lib,
  # Turns a definition's file into something a reader can open.
  relabel ? lib.id,
}:
{
  # An evaluated configuration's `options`.
  options,
  # Option path as written, e.g. `services.caddy.virtualHosts."a.example".extraConfig`.
  path,
  values ? false,
}:
let
  inherit (lib) concatMap concatStringsSep;

  # One piece per dot, except inside double quotes.
  segments = concatMap (
    piece: lib.optional (builtins.isList piece) (lib.findFirst (g: g != null) "" piece)
  ) (builtins.split ''"([^"]*)"|([^."]+)'' path);

  show = lib.showOption;
  fail = text: {
    ok = false;
    inherit text;
  };
  file = f: relabel (builtins.unsafeDiscardStringContext (toString f));
  bullets = lib.concatMapStrings (line: "\n  ${line}");

  ## Values: hidden when a name or the text suggests a secret. This is a second
  ## line of defence; secrets do not belong in the configuration at all.
  secretWords = [
    "password"
    "passwd"
    "passphrase"
    "secret"
    "token"
    "credential"
    "apikey"
    "api_key"
    "api-key"
    "private"
    "psk"
    "bearer"
    "authorization"
  ];
  # GOTCHA: replaceStrings, because Nix's regex engine can overflow the stack
  # on long strings.
  mentionsSecret =
    text:
    let
      lower = lib.toLower text;
    in
    builtins.replaceStrings secretWords (map (_: "") secretWords) lower != lower;
  secretName = name: mentionsSecret name || builtins.match "(.*[^a-z])?[Kk]eys?|.*Keys?" name != null;
  secretPath = lib.any secretName segments;

  renderString =
    text:
    if mentionsSecret text || builtins.length (builtins.split "://[^/@ ]*@" text) > 1 then
      "<hidden: may contain a secret>"
    else if builtins.stringLength text > 300 then
      "<string, ${toString (builtins.stringLength text)} characters>"
    else
      builtins.toJSON (builtins.unsafeDiscardStringContext text);

  render =
    depth: value:
    let
      try = builtins.tryEval value;
      v = try.value;
    in
    if !try.success then
      "<cannot be evaluated>"
    else if lib.isDerivation v then
      "<package ${v.name or "?"}>"
    else if builtins.isFunction v then
      "<function>"
    else if builtins.isString v || builtins.isPath v then
      renderString (toString v)
    else if (builtins.isAttrs v || builtins.isList v) && depth == 0 then
      "…"
    else if builtins.isList v then
      "[ ${lib.concatMapStrings (item: "${render (depth - 1) item} ") v}]"
    else if builtins.isAttrs v then
      "{ ${
        concatStringsSep "" (
          lib.mapAttrsToList (
            name: item:
            "${lib.strings.escapeNixIdentifier name} = ${
              if secretName name then "<hidden: named like a secret>" else render (depth - 1) item
            }; "
          ) v
        )
      }}"
    else
      builtins.toJSON v;
  showValue = value: if secretPath then "<hidden: named like a secret>" else render 4 value;

  ## Reports
  definitionLines =
    definitions:
    lib.unique (
      map (
        definition: file definition.file + lib.optionalString values "\n    ${showValue definition.value}"
      ) definitions
    );

  strength =
    priority:
    if priority >= 1500 then
      "the option's default"
    else if priority == 1000 then
      "mkDefault"
    else if priority == 100 then
      "normal"
    else if priority == 50 then
      "mkForce"
    else
      "mkOverride ${toString priority}";

  declared =
    option:
    let
      positions = option.declarationPositions or [ ];
      line = position: lib.optionalString (position.line or null != null) ":${toString position.line}";
    in
    if positions != [ ] then
      map (position: file position.file + line position) positions
    else
      map file (option.declarations or [ ]);

  reportOption =
    option:
    let
      definitions = option.definitionsWithLocations;
    in
    {
      ok = true;
      text =
        "${show segments}\nType: ${
          option.type.description or "unknown"
        }\nDeclared in:${bullets (declared option)}\n"
        + (
          if definitions == [ ] then
            "Not set, and it has no default."
          else
            "Set by (${strength option.highestPrio}):${bullets (definitionLines definitions)}"
            + lib.optionalString values "\nResult:\n  ${showValue option.value}"
        );
    };

  # `rest` is a key inside the option's value, so it has no declaration.
  reportKey =
    option: rest:
    let
      discharge =
        value:
        if value._type or null == "merge" then
          concatMap discharge value.contents
        else if value._type or null == "if" then
          lib.optionals value.condition (discharge value.content)
        else
          [ value ];
      # Nix resolves mkIf, mkMerge and mkForce separately at every key, so
      # follow the path the same way.
      follow =
        keys: candidates:
        let
          winners = lib.modules.filterOverrides (
            concatMap (
              candidate:
              map (value: {
                inherit (candidate) file;
                inherit value;
              }) (discharge candidate.value)
            ) candidates
          );
          key = builtins.head keys;
          descend =
            { file, value }:
            let
              bare = if value._type or null == "order" then value.content else value;
            in
            # A function could set anything: list it rather than leave it out.
            if builtins.isFunction bare then
              [ { inherit file value; } ]
            else
              lib.optional (builtins.isAttrs bare && bare ? ${key}) {
                inherit file;
                value = bare.${key};
              };
        in
        if keys == [ ] then winners else follow (builtins.tail keys) (concatMap descend winners);
      definitions = follow rest (map (d: { inherit (d) file value; }) option.definitionsWithLocations);
      parent = show (lib.take (builtins.length segments - builtins.length rest) segments);
    in
    if definitions == [ ] then
      fail "${show segments}: no such option, and nothing sets it inside ${parent}."
    else
      {
        ok = true;
        text =
          "${show segments}\nA key inside ${parent} (${option.type.description or "unknown type"})\nSet by:${
            bullets (lib.unique (map (d: file d.file) definitions))
          }"
          + lib.optionalString values "\nResult:\n  ${showValue (lib.attrByPath rest null option.value)}";
      };

  ## Lookup
  walk =
    node: rest:
    if lib.isOption node then
      if rest == [ ] then reportOption node else walkValue node rest (node.valueMeta or { }) rest
    else if rest == [ ] then
      {
        ok = true;
        text = "${if segments == [ ] then "The configuration" else show segments} contains:${
          bullets (builtins.filter (name: name != "_module") (builtins.attrNames node))
        }";
      }
    else if node ? ${builtins.head rest} then
      walk node.${builtins.head rest} (builtins.tail rest)
    else
      fail "${show segments}: no option named ${builtins.head rest} here.";

  # Into a submodule's own options, through any attrsOf around it. `inside` is
  # the whole path below `option`; `rest` is what is left of it to follow.
  walkValue =
    option: inside: meta: rest:
    let
      key = builtins.head rest;
      inner = meta.configuration.options;
    in
    if rest == [ ] then
      reportKey option inside
    else if meta ? configuration && inner ? ${key} then
      walk inner rest
    else if meta ? attrs.${key} then
      walkValue option inside meta.attrs.${key} (builtins.tail rest)
    else
      reportKey option inside;
in
walk options segments
