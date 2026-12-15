#!/usr/bin/env bash
# Bump, commit, tag. Stops there: pushing is push.sh, because a published tag
# is not withdrawn quietly.
#
#   release.sh minor                        every repo with work since its last tag
#   release.sh minor spine-platform-swift=patch   same, one overridden
#   release.sh spine-toolkit=minor          only that one
#   release.sh spine-toolkit=1.3.0          an explicit version, when a bump is not what you mean
#
# The marketplace is never optional: any plugin bump rewrites its Claude
# listing, so it is released alongside, at the highest increment of the release
# unless told otherwise with marketplace=<kind|version>. Both catalogues install
# each plugin from its release tag, so a release moves the source ref in both —
# in the Codex one only for plugins that ship a Codex manifest.
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"
. "$OPS_ROOT/leak-guard/roster.sh"

DRY=0
DEFAULT_KIND=""
EXPLICIT=""   # lines: name<TAB>value

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    major|minor|patch) DEFAULT_KIND="$arg" ;;
    *=*) EXPLICIT="$EXPLICIT${arg%%=*}	${arg#*=}
" ;;
    *) die "unrecognized argument '$arg'" ;;
  esac
done
[ -n "$DEFAULT_KIND" ] || [ -n "$EXPLICIT" ] || die "nothing asked for: give an increment, or name=<kind|version>"

explicit_for() { printf '%s' "$EXPLICIT" | awk -F'\t' -v n="$1" '$1 == n {print $2; exit}'; }

# A name nobody knows must not read as an empty release. Checked before the plan,
# so a typo says so instead of reporting there is nothing to do.
while IFS=$'\t' read -r n _; do
  [ -n "$n" ] || continue
  [ "$n" = marketplace ] || plugin_names | grep -qx "$n" \
    || die "no plugin named '$n' — the marketplace lists: $(plugin_names | tr '\n' ' ')"
done <<<"$EXPLICIT"
kind_rank() { case "$1" in patch) echo 1 ;; minor) echo 2 ;; major) echo 3 ;; *) echo 0 ;; esac; }

resolve_target() {  # name current_version -> "to<TAB>kind"
  local name="$1" cur="$2" want; want="$(explicit_for "$name")"
  [ -n "$want" ] || want="$DEFAULT_KIND"
  if is_semver "$want"; then echo "$want	$(kind_between "$cur" "$want")"
  else echo "$(bump "$cur" "$want")	$want"; fi
}

# --- plan ------------------------------------------------------------------

PLAN=""       # name<TAB>dir<TAB>from<TAB>to<TAB>kind<TAB>commits
TOP_RANK=0
mp="$(marketplace_path)"

while IFS= read -r name; do
  dir="$(checkout_path "$name")"
  cur="$(plugin_version "$dir")"
  want="$(explicit_for "$name")"
  n="$(unreleased_count "$dir")"
  if [ -z "$want" ]; then
    [ -n "$DEFAULT_KIND" ] || continue          # only named repos were asked for
    [ "$n" -gt 0 ] || continue                  # nothing to release here
  fi
  IFS=$'\t' read -r to kind <<<"$(resolve_target "$name" "$cur")"
  semver_gt "$to" "$cur" || die "$name: $to is not above the current $cur"
  ! has_tag "$dir" "$to" || die "$name already has a tag $to"
  r="$(kind_rank "$kind")"; [ "$r" -le "$TOP_RANK" ] || TOP_RANK="$r"
  PLAN="$PLAN$name	$dir	$cur	$to	$kind	$n
"
done < <(plugin_names)

[ -n "$PLAN" ] || die "no plugin has anything to release (see status.sh)"

mp_cur="$(marketplace_version)"
mp_want="$(explicit_for marketplace)"
if [ -z "$mp_want" ]; then
  case "$TOP_RANK" in 3) mp_want=major ;; 2) mp_want=minor ;; *) mp_want=patch ;; esac
fi
if is_semver "$mp_want"; then mp_to="$mp_want"; else mp_to="$(bump "$mp_cur" "$mp_want")"; fi
semver_gt "$mp_to" "$mp_cur" || die "marketplace: $mp_to is not above the current $mp_cur"
! has_tag "$mp" "$mp_to" || die "marketplace already has a tag $mp_to"

echo "plan:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  printf '  %-16s %-7s -> %-7s %-6s %s commit(s)  notes/%s-%s.md\n' "$name" "$from" "$to" "$kind" "$n" "$name" "$to"
  while IFS= read -r f; do
    [ "$f" = .claude-plugin/plugin.json ] || printf '  %-16s moves its version in %s too\n' "" "$f"
  done < <(host_manifests "$dir")
  while IFS= read -r f; do
    [ -z "$f" ] || printf '  %-16s moves its floor in %s\n' "" "$f"
  done < <(floor_files "$name")
done <<<"$PLAN"
printf '  %-16s %-7s -> %-7s %-6s (body generated)\n' marketplace "$mp_cur" "$mp_to" "$(kind_between "$mp_cur" "$mp_to")"
echo

# --- guards, before anything is touched ------------------------------------

echo "guards:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  guard_release_ready "$name" "$dir"; note "$name: on main, clean, not behind"
done <<<"$PLAN"
guard_release_ready marketplace "$mp"; note "marketplace: on main, clean, not behind"
guard_release_ready "spine-ops (release notes)" "$OPS_ROOT"; note "spine-ops: on main, clean, not behind"

# Every repo this release commits to reaches the public: the hooks must be there,
# and the notes become a commit body, so they are scanned before they are used.
hooks_guard() {  # name dir
  leak_hooks_ok "$2" || die "$1 has no leak-guard hooks — run spine-ops/leak-guard/install-hooks.sh"
}
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  hooks_guard "$name" "$dir"
done <<<"$PLAN"
hooks_guard "$(basename -- "$mp")" "$mp"
hooks_guard "$(basename -- "$OPS_ROOT")" "$OPS_ROOT"
note "leak-guard hooks installed in every repo"

notes_found=()
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  [ ! -s "$OPS_ROOT/notes/$name-$to.md" ] || notes_found+=("notes/$name-$to.md")
done <<<"$PLAN"
# A note becomes a commit body, which the commit-msg hook checks as a message
# (no path, so an allow never applies). Check it the same way here, one note at
# a time so the output says which note.
notes_bad=0
for f in ${notes_found[@]+"${notes_found[@]}"}; do
  if scan_out="$( cd "$OPS_ROOT" && "$OPS_ROOT/leak-guard/scan.sh" --message "$OPS_ROOT/$f" 2>&1 )"; then :; else
    printf '%s\n' "$scan_out" | sed "s#^#    $f: #" >&2
    notes_bad=1
  fi
done
[ "$notes_bad" -eq 0 ] || die "the release notes do not pass leak-guard — nothing was touched"
[ "${#notes_found[@]}" -eq 0 ] || note "release notes scanned clean"

missing=""
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  f="$OPS_ROOT/notes/$name-$to.md"
  [ -s "$f" ] || missing="$missing  $f
"
done <<<"$PLAN"
if [ -n "$missing" ]; then
  echo
  echo "the release body for each plugin is a file, and these are missing or empty:"
  printf '%s' "$missing"
  echo "write them, commit them, then run the same command again."
  [ "$DRY" -eq 1 ] || exit 2
else
  note "release notes present for every plugin"
fi

# --- verified: which suite each plugin's verify step runs ------------------
# A green full run stamps the tree it ran on, and a green `verified` run stamps
# `<tree> via <base>`, the base a tree stamped before it. The guards left every checkout
# clean on main, so HEAD's tree is the tree before the release: when it was
# stamped, only the tests that name the files the release rewrites, and the tests marked
# '# changed: always', are left.
# Decided here, before staging changes the tree.

PATHS=""      # lines: name<TAB>touched|full
echo
echo "verified:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  tree="$(git -C "$dir" rev-parse 'HEAD^{tree}')"; tree="${tree:0:7}"
  path=full
  if line="$(tree_verified "$dir")"; then
    how="a full run"
    read -r _ via base _ <<<"$line"
    [ "$via" != via ] || how="verified via ${base:0:7}"
    if [ -n "$(verify_touched_cmd "$name")" ]; then
      path=touched
      note "$name: tree $tree passed $how — the release runs the tests that name its files"
    else
      note "$name: tree $tree passed $how, but no verify_touched is declared — the release runs the full suite"
    fi
  else
    note "$name: no full or verified run of tree $tree — the release runs the full suite"
  fi
  PATHS="$PATHS$name	$path
"
done <<<"$PLAN"
path_for() { printf '%s' "$PATHS" | awk -F'\t' -v n="$1" '$1 == n {print $2; exit}'; }

[ "$DRY" -eq 0 ] || { echo; echo "--dry-run: stopping before verification and any change."; exit 0; }

# --- stage: every edit, in the working trees only --------------------------
# Verification has to run on the tree that gets tagged, so every version moves
# before it — and every edit is undone if anything after it fails.

STAGED=""     # lines: dir<TAB>file
stage() { STAGED="$STAGED$1	$2
"; }
abort() {
  while IFS=$'\t' read -r d f; do
    [ -n "$d" ] || continue
    # Under `set -e` a failed restore would exit here, before the message saying why.
    git -C "$d" checkout --quiet -- "$f" || echo "warning: could not restore $f in $d" >&2
  done <<<"$STAGED"
  die "$* — every staged edit was reverted, nothing was committed"
}

echo
echo "stage:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  while IFS= read -r f; do
    stage "$dir" "$f"
    "$OPS_ROOT/scripts/set-version.py" "$dir/$f" "$to" || abort "$name: could not set $to in $f"
  done < <(host_manifests "$dir")
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    stage "$dir" "$f"
    "$OPS_ROOT/scripts/set-version.py" "$dir/$f" "$to" --floor "$name" || abort "$name: $f quotes no floor to move"
  done < <(floor_files "$name")
  note "$name: $from -> $to"
done <<<"$PLAN"
stage "$mp" .claude-plugin/marketplace.json
CODEX_STAGED=0
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  "$OPS_ROOT/scripts/set-version.py" "$(manifest)" "$to" --plugin "$name" || abort "marketplace: could not list $name at $to"
  "$OPS_ROOT/scripts/set-version.py" "$(manifest)" "$to" --ref "$name" || abort "marketplace: could not point $name at $to"
  if [ -f "$dir/.codex-plugin/plugin.json" ]; then
    [ -f "$(codex_manifest)" ] || abort "marketplace: $name ships a Codex manifest, but there is no Codex catalogue at $(codex_manifest)"
    if [ "$CODEX_STAGED" -eq 0 ]; then stage "$mp" .agents/plugins/marketplace.json; CODEX_STAGED=1; fi
    "$OPS_ROOT/scripts/set-version.py" "$(codex_manifest)" "$to" --ref "$name" \
      || abort "marketplace: could not point $name at $to in the Codex catalogue"
  fi
  note "marketplace: $name source -> $to"
done <<<"$PLAN"
"$OPS_ROOT/scripts/set-version.py" "$(manifest)" "$mp_to" || abort "marketplace: could not set $mp_to"
note "marketplace: $mp_cur -> $mp_to"

echo
echo "verify:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  if [ "$(path_for "$name")" = touched ]; then
    files=()
    while IFS= read -r f; do files+=("$f"); done < <(host_manifests "$dir")
    while IFS= read -r f; do [ -z "$f" ] || files+=("$f"); done < <(floor_files "$name")
    cmd="$(verify_touched_cmd "$name")"
    log="$(mktemp)"
    if ( cd "$dir" && eval "$cmd" '"${files[@]}"' ) >"$log" 2>&1; then
      if grep -qxF 'touched: no test names these files' "$log"; then
        note "$name: no test names the files the release rewrites; the tree passed a full run before the bump"
      else
        note "$name: touched files verified at $to"
      fi
      rm -f "$log"
      continue
    fi
    tail -n 40 "$log" | sed 's/^/    /'
    abort "$name failed its own verification at $to (full log: $log)"
  fi
  cmd="$(verify_cmd "$name")"
  [ -n "$cmd" ] || { note "$name: no verify declared — skipped"; continue; }
  note "$name: full suite ($cmd) — this takes minutes"
  log="$(mktemp)"
  if ( cd "$dir" && eval "$cmd" ) >"$log" 2>&1; then
    rm -f "$log"
    note "$name: $cmd passed at $to"
  else
    tail -n 40 "$log" | sed 's/^/    /'
    abort "$name failed its own verification at $to (full log: $log)"
  fi
done <<<"$PLAN"

# --- commit and tag --------------------------------------------------------

echo
echo "release:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  while IFS= read -r f; do
    git -C "$dir" add "$f"
  done < <(host_manifests "$dir")
  while IFS= read -r f; do
    [ -z "$f" ] || git -C "$dir" add "$f"
  done < <(floor_files "$name")
  git -C "$dir" commit --quiet -F - <<COMMIT
chore: release $to

$(cat "$OPS_ROOT/notes/$name-$to.md")
COMMIT
  git -C "$dir" tag "$to"
  note "$name $to committed and tagged ($(git -C "$dir" rev-parse --short HEAD))"
done <<<"$PLAN"

body="Plugin versions this release carries:"
while IFS=$'\t' read -r name dir from to kind n; do
  [ -n "$name" ] || continue
  body="$body
- $name $from -> $to"
done <<<"$PLAN"
git -C "$mp" add .claude-plugin/marketplace.json
[ "$CODEX_STAGED" -eq 0 ] || git -C "$mp" add .agents/plugins/marketplace.json
git -C "$mp" commit --quiet -F - <<COMMIT
chore: release $mp_to

$body
COMMIT
git -C "$mp" tag "$mp_to"
note "marketplace $mp_to committed and tagged ($(git -C "$mp" rev-parse --short HEAD))"

echo
echo "nothing is pushed. review, then: scripts/push.sh"
