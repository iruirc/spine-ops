#!/usr/bin/env bash
# What state is the family in? Read-only.
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

case "${1:-}" in
  -h|--help) sed -n '2p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; echo "usage: $(basename "${BASH_SOURCE[0]}")"; exit 0 ;;
  "") ;;
  *) echo "error: $(basename "${BASH_SOURCE[0]}") takes no arguments" >&2; exit 2 ;;
esac

row() {
  local name="$1" dir="$2" ver="$3"
  printf '%-26s %-8s %-7s %-9s %-8s %s\n' \
    "$name" "$ver" "$(latest_tag "$dir" || echo -)" \
    "$(current_branch "$dir")" "$(ahead_behind "$dir")" \
    "$(is_clean "$dir" && echo clean || echo DIRTY)"
}

printf '%-26s %-8s %-7s %-9s %-8s %s\n' REPO VERSION TAG BRANCH AH/BE TREE
mp="$(marketplace_path)"
row marketplace "$mp" "$(marketplace_version)"
while IFS= read -r n; do
  d="$(checkout_path "$n")"
  row "$n" "$d" "$(plugin_version "$d")"
done < <(plugin_names)

echo
echo "unreleased commits since the highest tag:"
note "marketplace: $(unreleased_count "$mp")"
while IFS= read -r n; do
  note "$n: $(unreleased_count "$(checkout_path "$n")")"
done < <(plugin_names)

# What leak-guard says about the hooks and the stoplist. Read-only, and never
# fails the table above: a red line here is information, not an error.
echo
echo "leak-guard:"
guard_out="$("$OPS_ROOT/leak-guard/install-hooks.sh" --check 2>&1 </dev/null)" || true
printf '%s\n' "$guard_out" | sed 's/^/  /'

# The folder above the checkouts is not a repository, so the file that loads WORKSPACE.md into
# every Claude Code session started there is lost with each new clone, and so is the symlink through
# which Codex gets WORKSPACE.md. Information, like the above.
echo
echo "workspace:"
import="@$(basename -- "$OPS_ROOT")/WORKSPACE.md"
claude_md="$(dirname -- "$OPS_ROOT")/CLAUDE.md"
if [ ! -f "$claude_md" ]; then state=missing
elif grep -qxF -- "$import" "$claude_md"; then state=ok
else state="no import"
fi
printf '  %-26s %s\n' CLAUDE.md "$state"
[ "$state" = ok ] || note "  fix, from the folder above the checkouts: printf '$import\\n' >> CLAUDE.md"
agents_md="$(dirname -- "$OPS_ROOT")/AGENTS.md"
if [ -L "$agents_md" ] && [ "$agents_md" -ef "$OPS_ROOT/WORKSPACE.md" ]; then state=ok
elif [ ! -e "$agents_md" ] && [ ! -L "$agents_md" ]; then state=missing
else state="not a link"
fi
printf '  %-26s %s\n' AGENTS.md "$state"
[ "$state" = ok ] || note "  fix, from the folder above the checkouts: ln -s $(basename -- "$OPS_ROOT")/WORKSPACE.md AGENTS.md"
# The test suites run files in parallel when a jobs setting asks for it and GNU parallel is there.
if command -v parallel >/dev/null 2>&1; then state=ok; else state=missing; fi
printf '  %-26s %s\n' parallel "$state"
[ "$state" = ok ] || note "  install: brew install parallel"
# The development settings of each plugin: dev.local.conf beside dev.conf at the plugin root, and the
# environment above both. Read with grep and sed, never sourced: a comment line never matches, blanks
# around the key and the value are trimmed, the last line of a key wins, and an empty value is unset.
conf_value() {
  [ -f "$1" ] || return 0
  grep -E "^[[:space:]]*$2[[:space:]]*=" "$1" | tail -n 1 \
    | sed -e 's/^[^=]*=[[:space:]]*//' -e 's/[[:space:]]*$//' || true
}
# The keys dev.conf declares, one per line with its environment variables: a block (lines up to a
# blank one) holding a "# env: VAR [VAR]" line and a "key=..." or "# key=..." line.
declared_keys() {
  awk '
    function flush() { if (key != "" && envs != "") print key "\t" envs; key = ""; envs = "" }
    /^[[:space:]]*$/ { flush(); next }
    /^#[[:space:]]*env:/ { e = $0; sub(/^#[[:space:]]*env:[[:space:]]*/, "", e); sub(/[[:space:]]*$/, "", e); envs = e; next }
    /^#?[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=/ {
      k = $0; sub(/^#?[[:space:]]*/, "", k); sub(/[[:space:]]*=.*$/, "", k); key = k
    }
    END { flush() }
  ' "$1"
}
local_on=0
while IFS= read -r n; do
  d="$(checkout_path "$n")"
  [ -f "$d/dev.conf" ] || continue
  printf '  %s\n' "dev $n"
  while IFS=$'\t' read -r key envs; do
    v=""; src=unset
    for e in $envs; do
      case "$e" in ''|[0-9]*|*[!A-Za-z0-9_]*) continue ;; esac
      if [ -n "${!e:-}" ]; then v="${!e}"; src=env; break; fi
    done
    if [ "$src" = unset ]; then
      v="$(conf_value "$d/dev.local.conf" "$key")"
      if [ -n "$v" ]; then src=local; else
        v="$(conf_value "$d/dev.conf" "$key")"
        if [ -n "$v" ]; then src=default; fi
      fi
    fi
    [ "$src" = unset ] && v=-
    printf '    %-14s %s\n' "$key" "$v ($src)"
    if [ "$key" = jobs ] && [ "$src" != default ]; then
      case "$v" in ''|*[!0-9]*) ;; *) if [ "$v" -gt 1 ]; then local_on=1; fi ;; esac
    fi
  done < <(declared_keys "$d/dev.conf")
done < <(plugin_names)
# Installed but never asked for, the suites still run one file at a time, and nothing else says so.
if [ "$state" = ok ] && [ "$local_on" = 0 ]; then
  note "  turn on: put jobs=<N> in dev.local.conf of each plugin (see README, New machine)"
fi
exit 0
