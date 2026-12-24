# Usage: karabiner-merge-rule [--remove] <karabiner.json> <rule.json>
# Adds a complex-modification rule to every Karabiner profile, replacing any
# earlier rule with the same description, and keeps everything else the
# Karabiner app wrote (docs/htpc.md#remote-control). With --remove it only takes
# the rule out, and does nothing when it is not there.
remove=false
if [ "$1" = --remove ]; then
  remove=true
  shift
fi
file=$1
rule=$2

if [ -L "$file" ]; then
  echo "karabiner-merge-rule: $file is a symlink; leaving it alone" >&2
  exit 0
fi
if "$remove"; then
  if [ ! -s "$file" ] || ! jq -e --slurpfile rule "$rule" '
    any(.profiles[]?.complex_modifications.rules[]?; .description == $rule[0].description)
  ' "$file" > /dev/null; then
    exit 0
  fi
fi
mkdir -p "$(dirname "$file")"
if [ ! -s "$file" ]; then
  printf '%s\n' '{"profiles":[{"name":"Default profile","selected":true}]}' > "$file"
fi

tmp=$(mktemp "$file.XXXXXX")
trap 'rm -f "$tmp"' EXIT
jq --slurpfile rule "$rule" --argjson remove "$remove" '
  .profiles |= map(
    .complex_modifications.rules =
      ((.complex_modifications.rules // [])
        | map(select(.description != $rule[0].description)))
      + (if $remove then [] else $rule end)
  )' "$file" > "$tmp"
chmod 600 "$tmp"
mv "$tmp" "$file"
trap - EXIT
