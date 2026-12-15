#!/usr/bin/env bash
# The invariants nobody was checking. Read-only; exits 1 on any breach.
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

case "${1:-}" in
  -h|--help) sed -n '2p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; echo "usage: $(basename "${BASH_SOURCE[0]}")"; exit 0 ;;
  "") ;;
  *) echo "error: $(basename "${BASH_SOURCE[0]}") takes no arguments" >&2; exit 2 ;;
esac

fail=0
bad() { echo "FAIL  $*"; fail=1; }
good() { echo "ok    $*"; }

mp="$(marketplace_path)"

# 1. Every plugin the marketplace advertises must be reachable on this disk,
#    or a release silently skips it.
while IFS= read -r n; do
  if p="$(jq -r --arg n "$n" '.checkouts[$n].path // empty' "$CONFIG")" && [ -n "$p" ]; then
    good "$n is listed and has a checkout"
  else
    bad "$n is advertised by the marketplace but repos.json has no checkout for it"
  fi
done < <(plugin_names)

# 2. A checkout for something the marketplace no longer lists is stale config.
while IFS= read -r n; do
  plugin_names | grep -qx "$n" || bad "repos.json declares '$n', which the marketplace does not list"
done < <(jq -r '.checkouts | keys[]' "$CONFIG")

# 3. The two places a plugin's version is written must agree. This is the pair
#    that silently drifts: the marketplace is edited by hand, the plugin bumps
#    itself, and nothing has ever compared them.
while IFS= read -r n; do
  d="$(checkout_path "$n")" || continue
  own="$(plugin_version "$d")"; listed="$(listed_version "$n")"
  if [ "$own" = "$listed" ]; then good "$n $own matches the marketplace listing"
  else bad "$n declares $own, the marketplace lists $listed"; fi
done < <(plugin_names)

# 3b. A plugin that ships to Codex too writes its version in a second manifest,
#     which release.sh moves and a hand edit forgets.
while IFS= read -r n; do
  d="$(checkout_path "$n")" || continue
  [ -f "$d/.codex-plugin/plugin.json" ] || continue
  own="$(plugin_version "$d")"; codex="$(jq -r '.version' "$d/.codex-plugin/plugin.json")"
  if [ "$own" = "$codex" ]; then good "$n $own matches its Codex manifest"
  else bad "$n declares $own, its Codex manifest $codex"; fi
done < <(plugin_names)

# 3c. Each catalogue installs a plugin from its release tag, never from main: the
#     Claude entry's source ref is the version it lists. 3 ties that version to
#     plugin.json and 4 to a tag, so the ref names a release that exists.
if ref_errors="$(claude_ref_errors)"; then
  good "Claude marketplace installs every plugin from its release tag"
else
  while IFS= read -r error; do [ -z "$error" ] || bad "$error"; done <<<"$ref_errors"
fi

# 4. A declared version with no tag is a release nobody can check out again.
check_tagged() {
  local label="$1" dir="$2" ver="$3"
  if has_tag "$dir" "$ver"; then good "$label $ver is tagged"
  else bad "$label declares $ver but has no tag $ver"; fi
}
check_tagged marketplace "$mp" "$(marketplace_version)"
while IFS= read -r n; do
  d="$(checkout_path "$n")"; check_tagged "$n" "$d" "$(plugin_version "$d")"
done < <(plugin_names)

# 5. The name in plugin.json is what the manifest binds against.
while IFS= read -r n; do
  d="$(checkout_path "$n")"
  own="$(jq -r '.name' "$d/.claude-plugin/plugin.json")"
  [ "$own" = "$n" ] || bad "checkout at $d calls itself '$own', the marketplace calls it '$n'"
done < <(plugin_names)

# 5b. Codex has its own Git-backed catalogue, but not its own authoritative
#     roster or version copies. It is the exact projection of plugins that ship
#     a .codex-plugin manifest, with canonical GitHub sources, the release tag as
#     ref, and install policy.
if codex_errors="$(codex_marketplace_errors)"; then
  good "Codex marketplace matches every plugin that ships a Codex manifest"
else
  while IFS= read -r error; do [ -z "$error" ] || bad "$error"; done <<<"$codex_errors"
fi

# 6. A platform may only name core skills that exist in the oldest core its own
#    dependency range admits. The floor is declared once and then nothing holds
#    it: this is what holds it. The lint exits 0 when it could not reach the
#    floor's tag and says so in its output, so a pass has to be read, not assumed.
core_dir="$(checkout_path spine-toolkit)"
while IFS= read -r n; do
  [ "$n" != "spine-toolkit" ] || continue
  d="$(checkout_path "$n")"
  [ -f "$d/.claude-plugin/plugin.json" ] || continue
  if ! out="$("$core_dir/scripts/lint-core-refs.sh" "$d" --core "$core_dir" 2>&1)"; then
    bad "$n names core skills its declared floor does not have, or declares no floor"
    echo "$out" | sed 's/^/      /'
  elif [[ "$out" == *"NOT the declared floor"* ]]; then
    bad "$n was not checked against its declared floor: it does not resolve in $core_dir"
    echo "$out" | sed 's/^/      /'
  else
    good "$n names only core skills its floor has"
  fi
done < <(plugin_names)

# 7. A repository's instructions for agents live in its AGENTS.md; CLAUDE.md only imports it.
#    Two files with rules drift apart, which is how this rule came to be.
while IFS= read -r n; do
  d="$(checkout_path "$n")"
  if agents_errors="$(agents_md_errors "$d")"; then
    good "$n keeps its instructions in AGENTS.md"
  else
    while IFS= read -r error; do [ -z "$error" ] || bad "$n: $error"; done <<<"$agents_errors"
  fi
done < <(jq -r '.checkouts | keys[]' "$CONFIG")

exit "$fail"
