#!/usr/bin/env bash
# Tests karabiner-merge-rule (modules/_hm/workstation-desktop/karabiner-merge-rule.sh).
# Usage: htpc-switch-karabiner-test.sh <rule.json>
set -euo pipefail
rule=$1
desc=$(jq -r .description "$rule")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# 1. A missing file is created with the rule.
karabiner-merge-rule "$work/new/karabiner.json" "$rule"
[ "$(jq '.profiles[0].complex_modifications.rules | length' "$work/new/karabiner.json")" = 1 ] || fail "missing file"
[ "$(stat -c %a "$work/new/karabiner.json")" = 600 ] || fail "mode not 600"
echo "ok   missing file created"

# 2. Existing settings, a user rule and an older copy of our rule in two
#    profiles: the user's settings and rule stay, ours appears exactly once.
cat > "$work/k.json" <<JSON
{"global":{"show_in_menu_bar":false},
 "profiles":[
  {"name":"Default profile","selected":true,"virtual_hid_keyboard":{"keyboard_type_v2":"ansi"},
   "complex_modifications":{"rules":[{"description":"user rule","manipulators":[]},
                                     {"description":"$desc","manipulators":["old"]}]}},
  {"name":"Second","simple_modifications":[{"from":{"key_code":"caps_lock"},"to":[{"key_code":"escape"}]}]}]}
JSON
karabiner-merge-rule "$work/k.json" "$rule"
jq -e '.global.show_in_menu_bar == false' "$work/k.json" >/dev/null || fail "global lost"
jq -e '.profiles[0].virtual_hid_keyboard.keyboard_type_v2 == "ansi"' "$work/k.json" >/dev/null || fail "profile setting lost"
jq -e '.profiles[1].simple_modifications | length == 1' "$work/k.json" >/dev/null || fail "simple modification lost"
jq -e '[.profiles[0].complex_modifications.rules[].description] == ["user rule", $d]' --arg d "$desc" "$work/k.json" >/dev/null || fail "profile 0 rules"
jq -e '[.profiles[1].complex_modifications.rules[].description] == [$d]' --arg d "$desc" "$work/k.json" >/dev/null || fail "profile 1 rules"
jq -e --slurpfile r "$rule" '.profiles[0].complex_modifications.rules[1] == $r[0]' "$work/k.json" >/dev/null || fail "old rule not replaced"
echo "ok   existing settings kept, rule replaced"

# 3. Running again changes nothing.
cp "$work/k.json" "$work/before.json"
karabiner-merge-rule "$work/k.json" "$rule"
cmp -s "$work/before.json" "$work/k.json" || fail "not idempotent"
echo "ok   idempotent"

# 4. A symlinked file is left alone.
echo '{"profiles":[]}' > "$work/target.json"
cp "$work/target.json" "$work/target.orig"
ln -s "$work/target.json" "$work/link.json"
karabiner-merge-rule "$work/link.json" "$rule" 2>/dev/null
if [ ! -L "$work/link.json" ] || ! cmp -s "$work/target.orig" "$work/target.json"; then
  fail "symlink touched"
fi
echo "ok   symlink left alone"

# 5. The rule maps the remote's Home button to the Hammerspoon hotkey.
jq -e '.manipulators[0].from.consumer_key_code == "ac_home"
       and .manipulators[0].to[0].key_code == "tab"
       and .manipulators[0].to[0].modifiers == ["left_control", "left_option"]' "$rule" >/dev/null || fail "rule shape"
echo "ok   rule maps ac_home to ctrl+option+tab"

# 6. --remove takes out only our rule, and touches nothing when it is absent.
karabiner-merge-rule --remove "$work/k.json" "$rule"
jq -e '[.profiles[].complex_modifications.rules[].description] == ["user rule"]' "$work/k.json" >/dev/null || fail "rule not removed"
jq -e '.global.show_in_menu_bar == false and (.profiles[1].simple_modifications | length == 1)' "$work/k.json" >/dev/null || fail "remove lost settings"
touch -d @0 "$work/k.json"
karabiner-merge-rule --remove "$work/k.json" "$rule"
[ "$(stat -c %Y "$work/k.json")" = 0 ] || fail "remove rewrote an unaffected file"
karabiner-merge-rule --remove "$work/absent/karabiner.json" "$rule"
[ ! -e "$work/absent" ] || fail "remove created a file"
echo "ok   remove takes out only our rule"
