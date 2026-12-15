#!/usr/bin/env bash
# Shared by every command here. Sourced, never executed.
#
# One rule shapes the rest: the roster of plugins comes from the marketplace's
# own manifest, and repos.json says only where those plugins sit on this disk.
# A second roster would drift from the first, which is how the marketplace went
# a whole release without a tag.

# Before `set`: sourced from another shell, it must leave that shell's options alone.
[ -n "${BASH_VERSION:-}" ] || { echo "lib.sh is bash: source it from a bash script" >&2; return 1 2>/dev/null || exit 1; }
set -euo pipefail

OPS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$OPS_ROOT/repos.json"

die() { echo "error: $*" >&2; exit 1; }
note() { echo "  $*"; }

[ -f "$CONFIG" ] || die "no repos.json at $CONFIG"
command -v jq >/dev/null || die "jq is required"

# --- the config: paths only ------------------------------------------------

marketplace_path() {
  local p; p="$(jq -r '.marketplace.path' "$CONFIG")"
  [ "$p" != "null" ] || die "repos.json declares no marketplace path"
  ( cd "$OPS_ROOT/$p" && pwd ) 2>/dev/null || die "marketplace checkout not found: $OPS_ROOT/$p"
}

checkout_path() {
  local name="$1" p
  p="$(jq -r --arg n "$name" '.checkouts[$n].path // empty' "$CONFIG")"
  [ -n "$p" ] || die "repos.json has no checkout for '$name' — add it, or the release cannot reach that plugin"
  ( cd "$OPS_ROOT/$p" && pwd ) 2>/dev/null || die "checkout for '$name' not found: $OPS_ROOT/$p"
}

verify_cmd() { jq -r --arg n "$1" '.checkouts[$n].verify // empty' "$CONFIG"; }

# Runs from the checkout's root with the paths of the files a release rewrote,
# and only the tests that name them. Empty: the release always runs `verify`.
verify_touched_cmd() { jq -r --arg n "$1" '.checkouts[$n].verify_touched // empty' "$CONFIG"; }

# Exit 0 and print the stamp line when the checkout's current tree is in its
# stamp. A line is a tree a green full run left, or `<tree> via <base>` from a
# green `verified` run chained to one; the tree is the first field, compared
# whole.
tree_verified() {
  local tree stamp
  tree="$(git -C "$1" rev-parse 'HEAD^{tree}')" || return 1
  stamp="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)/spine-verified-trees" || return 1
  [ -f "$stamp" ] || return 1
  awk -v t="$tree" '$1 == t { print; found = 1; exit } END { exit !found }' "$stamp"
}

# Files that quote the plugin's own version as a dependency floor and move with it.
floor_files() { jq -r --arg n "$1" '.checkouts[$n].floor_files // [] | .[]' "$CONFIG"; }

# --- the roster: from the marketplace manifest -----------------------------

manifest() { echo "$(marketplace_path)/.claude-plugin/marketplace.json"; }

codex_manifest() { echo "$(marketplace_path)/.agents/plugins/marketplace.json"; }

plugin_names() { jq -r '.plugins[].name' "$(manifest)"; }

# The Codex catalogue is a projection of the canonical Claude roster: every
# plugin with a Codex manifest appears exactly once, and no Claude-only plugin
# appears there. It carries Git sources, not copied versions; each source's ref
# is the plugin's release tag, which release.sh moves. This validator is what
# prevents the projection from drifting.
codex_marketplace_errors() {
  local file expected actual fail=0 n p d repo expected_url ref ver
  file="$(codex_manifest)"
  if [ ! -f "$file" ]; then
    echo "Codex marketplace is missing: $file"
    return 1
  fi
  if ! jq -e 'type == "object" and (.plugins | type == "array")' "$file" >/dev/null 2>&1; then
    echo "Codex marketplace is not a valid catalogue: $file"
    return 1
  fi

  if [ "$(jq -r '.name // empty' "$file")" != "$(jq -r '.name // empty' "$(manifest)")" ]; then
    echo "Codex and Claude marketplaces have different names"
    fail=1
  fi

  expected="$({
    while IFS= read -r n; do
      d="$(checkout_path "$n")"
      [ ! -f "$d/.codex-plugin/plugin.json" ] || printf '%s\n' "$n"
    done < <(plugin_names)
  } | sort)"
  actual="$(jq -r '.plugins[].name' "$file" | sort)"
  if [ "$actual" != "$expected" ]; then
    echo "Codex marketplace roster differs from the plugins that ship Codex manifests"
    fail=1
  fi

  while IFS= read -r n; do
    [ -n "$n" ] || continue
    p="$(jq -r --arg n "$n" '.checkouts[$n].path // empty' "$CONFIG")"
    if [ -z "$p" ]; then
      echo "Codex marketplace lists '$n', but repos.json has no checkout for it"
      fail=1
      continue
    fi
    d="$(cd "$OPS_ROOT/$p" 2>/dev/null && pwd)" || {
      echo "Codex marketplace checkout for '$n' is missing"
      fail=1
      continue
    }
    if [ ! -f "$d/.codex-plugin/plugin.json" ]; then
      echo "Codex marketplace lists '$n', but its checkout has no Codex manifest"
      fail=1
      continue
    fi
    repo="$(jq -r '.repository // empty' "$d/.codex-plugin/plugin.json")"
    expected_url="${repo%.git}.git"
    if ! jq -e --arg n "$n" --arg url "$expected_url" '
      [.plugins[] | select(.name == $n)] as $entries |
      ($entries | length) == 1 and
      $entries[0].source.source == "url" and
      $entries[0].source.url == $url and
      $entries[0].policy.installation == "AVAILABLE" and
      $entries[0].policy.authentication == "ON_INSTALL" and
      ($entries[0].category | type == "string" and length > 0)
    ' "$file" >/dev/null; then
      echo "Codex marketplace entry for '$n' has the wrong Git source or policy"
      fail=1
    fi
    ref="$(jq -r --arg n "$n" '[.plugins[] | select(.name == $n)][0].source.ref // ""' "$file")"
    ver="$(jq -r '.version // ""' "$d/.codex-plugin/plugin.json")"
    if [ "$ref" != "$ver" ]; then
      echo "Codex marketplace entry for '$n' points at ref '$ref', not its version '$ver'"
      fail=1
    fi
  done <<<"$actual"

  return "$fail"
}

# Each Claude catalogue entry installs its plugin from the release tag, never
# from the default branch: its source ref is the version it lists. One line per
# entry that breaks this; exit 1 if there was any.
claude_ref_errors() {
  local fail=0 n ref ver
  # \x1f, not a tab: read folds runs of a whitespace separator, and an empty ref would vanish.
  while IFS=$'\x1f' read -r n ref ver; do
    [ -n "$n" ] || continue
    if [ "$ref" != "$ver" ]; then
      echo "Claude marketplace entry for '$n' points at ref '$ref', not its version '$ver'"
      fail=1
    fi
  done < <(jq -r '.plugins[] | [.name, (.source.ref? // ""), (.version // "")] | join("\u001f")' "$(manifest)")
  return "$fail"
}

# A checkout keeps its instructions for agents in AGENTS.md, and its CLAUDE.md is
# nothing but the import of it. Two files with rules drift apart; one file and an
# import cannot. A symlink does not count as the import: not every tool follows it.
agents_md_errors() {
  local d="$1" fail=0
  if [ ! -f "$d/AGENTS.md" ]; then
    echo "no AGENTS.md"
    fail=1
  elif [ ! -s "$d/AGENTS.md" ]; then
    echo "AGENTS.md is empty"
    fail=1
  fi
  if [ -L "$d/CLAUDE.md" ] || [ ! -f "$d/CLAUDE.md" ] || [ "$(cat "$d/CLAUDE.md")" != "@AGENTS.md" ]; then
    echo "CLAUDE.md is not the one line @AGENTS.md"
    fail=1
  fi
  if [ -e "$d/.claude/CLAUDE.md" ] || [ -L "$d/.claude/CLAUDE.md" ]; then
    echo ".claude/CLAUDE.md is still there"
    fail=1
  fi
  return "$fail"
}

# Version a plugin is listed at IN THE MARKETPLACE, which is a different fact
# from the version its own plugin.json carries. check.sh exists because the two
# can disagree.
listed_version() { jq -r --arg n "$1" '.plugins[] | select(.name == $n) | .version' "$(manifest)"; }

marketplace_version() { jq -r '.version' "$(manifest)"; }

plugin_version() {
  local f="$1/.claude-plugin/plugin.json"
  [ -f "$f" ] || die "no plugin.json under $1"
  jq -r '.version' "$f"
}

# Every host manifest that states the plugin's version, relative to its checkout:
# Claude Code's always, Codex's when the plugin ships one. A release moves them together.
host_manifests() {
  echo .claude-plugin/plugin.json
  [ ! -f "$1/.codex-plugin/plugin.json" ] || echo .codex-plugin/plugin.json
}

# --- semver ----------------------------------------------------------------

is_semver() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

# Highest semver tag in a checkout, empty when it has none. `git describe` is
# wrong here: it answers "nearest tag by topology", and a release asks "what is
# the highest version so far".
latest_tag() {
  git -C "$1" tag --list '[0-9]*.[0-9]*.[0-9]*' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1
}

bump() {
  local v="$1" kind="$2" major minor patch
  is_semver "$v" || die "cannot bump '$v': not a semver"
  IFS=. read -r major minor patch <<<"$v"
  case "$kind" in
    major) echo "$((major + 1)).0.0" ;;
    minor) echo "$major.$((minor + 1)).0" ;;
    patch) echo "$major.$minor.$((patch + 1))" ;;
    *) die "unknown increment '$kind' (want major, minor or patch)" ;;
  esac
}

# The increment an explicit version amounts to. A named version carries no word
# for its size, and without deriving one the marketplace has no signal and falls
# to patch — so the same release lands differently depending on whether it was
# spelled `minor` or `1.4.0`.
kind_between() {
  local amaj amin apat bmaj bmin bpat
  is_semver "$1" && is_semver "$2" || die "cannot compare '$1' and '$2': not both semver"
  IFS=. read -r amaj amin apat <<<"$1"
  IFS=. read -r bmaj bmin bpat <<<"$2"
  if [ "$bmaj" -ne "$amaj" ]; then echo major
  elif [ "$bmin" -ne "$amin" ]; then echo minor
  else echo patch; fi
}

semver_gt() {
  [ "$1" != "$2" ] || return 1
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$1" ]
}

# --- git state -------------------------------------------------------------

current_branch() { git -C "$1" branch --show-current; }
is_clean() { [ -z "$(git -C "$1" status --porcelain)" ]; }
has_tag() { git -C "$1" rev-parse -q --verify "refs/tags/$2" >/dev/null 2>&1; }

# Commits since the highest tag — how a bare `release.sh minor` decides which
# repositories have anything to release at all. No tag yet means everything.
unreleased_count() {
  local dir="$1" tag; tag="$(latest_tag "$dir")"
  if [ -n "$tag" ]; then git -C "$dir" rev-list --count "$tag..HEAD"
  else git -C "$dir" rev-list --count HEAD; fi
}

ahead_behind() {
  local dir="$1" br; br="$(current_branch "$dir")"
  if git -C "$dir" rev-parse -q --verify "origin/$br" >/dev/null 2>&1; then
    echo "$(git -C "$dir" rev-list --count "origin/$br..$br")/$(git -C "$dir" rev-list --count "$br..origin/$br")"
  else
    echo "-/-"
  fi
}

# Refuses everything a release must not start from. Fetch first: "not behind"
# is a claim about the remote, and a stale remote-tracking ref cannot support it.
guard_release_ready() {
  local name="$1" dir="$2" br
  git -C "$dir" fetch origin --quiet 2>/dev/null || true
  br="$(current_branch "$dir")"
  [ "$br" = "main" ] || die "$name is on '$br', not main"
  is_clean "$dir" || die "$name has uncommitted changes"
  if git -C "$dir" rev-parse -q --verify "origin/$br" >/dev/null 2>&1; then
    [ "$(git -C "$dir" rev-list --count "$br..origin/$br")" -eq 0 ] \
      || die "$name is behind origin/$br — pull before releasing"
  fi
}
