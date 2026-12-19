# Usage: karabiner-merge-rule <karabiner.json> <rule.json>
# Adds a complex-modification rule to every Karabiner profile, replacing any
# earlier rule with the same description, and keeps everything else the
# Karabiner app wrote (docs/htpc.md#remote-control).
file=$1
rule=$2

if [ -L "$file" ]; then
  echo "karabiner-merge-rule: $file is a symlink; leaving it alone" >&2
  exit 0
fi
mkdir -p "$(dirname "$file")"
if [ ! -s "$file" ]; then
  printf '%s\n' '{"profiles":[{"name":"Default profile","selected":true}]}' > "$file"
fi

tmp=$(mktemp "$file.XXXXXX")
trap 'rm -f "$tmp"' EXIT
jq --slurpfile rule "$rule" '
  .profiles |= map(
    .complex_modifications.rules =
      ((.complex_modifications.rules // [])
        | map(select(.description != $rule[0].description)))
      + $rule
  )' "$file" > "$tmp"
chmod 600 "$tmp"
mv "$tmp" "$file"
trap - EXIT
