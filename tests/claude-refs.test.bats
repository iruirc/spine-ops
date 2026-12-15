#!/usr/bin/env bats
# The Claude catalogue installs each plugin from its release tag, never from
# main: an entry's source ref is the version it lists.

setup() {
  W="$(mktemp -d)"
  mkdir -p "$W/ops/scripts" "$W/market/.claude-plugin"
  cp "$BATS_TEST_DIRNAME/../scripts/lib.sh" "$W/ops/scripts/lib.sh"
  cat > "$W/ops/repos.json" <<'JSON'
{ "marketplace": { "path": "../market" }, "checkouts": {} }
JSON
  . "$W/ops/scripts/lib.sh"
}

teardown() { rm -rf "$W"; }

write_claude_marketplace() {  # source object for the one entry
  cat > "$W/market/.claude-plugin/marketplace.json" <<JSON
{
  "name": "test",
  "version": "1.0.0",
  "plugins": [
    {
      "name": "platform",
      "version": "1.0.0",
      "source": $1
    }
  ]
}
JSON
}

@test "an entry whose ref is its version passes" {
  write_claude_marketplace '{ "source": "github", "repo": "example/platform", "ref": "1.0.0" }'
  run claude_ref_errors
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "an entry on main is refused" {
  write_claude_marketplace '{ "source": "github", "repo": "example/platform", "ref": "main" }'
  run claude_ref_errors
  [ "$status" -ne 0 ]
  [[ "$output" == *"Claude marketplace entry for 'platform' points at ref 'main', not its version '1.0.0'"* ]] || { echo "$output"; return 1; }
}

@test "an entry with no ref is refused: it would follow the default branch" {
  write_claude_marketplace '{ "source": "github", "repo": "example/platform" }'
  run claude_ref_errors
  [ "$status" -ne 0 ]
  [[ "$output" == *"points at ref '', not its version '1.0.0'"* ]] || { echo "$output"; return 1; }
}
