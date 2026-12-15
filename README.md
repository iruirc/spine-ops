# spine-ops

[![license](https://img.shields.io/github/license/iruirc/spine-ops?color=555)](LICENSE)
[![last commit](https://img.shields.io/github/last-commit/iruirc/spine-ops?label=last%20commit&color=888)](https://github.com/iruirc/spine-ops/commits/main)

Maintenance for the `spine-toolkit` family: the plugins, and the marketplace that lists them.

| Repository | Released | License | Last commit | What it is |
|---|---|---|---|---|
| [**spine-toolkit**](https://github.com/iruirc/spine-toolkit) | [![](https://img.shields.io/github/v/tag/iruirc/spine-toolkit?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-toolkit/tags) | ![](https://img.shields.io/github/license/iruirc/spine-toolkit?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-toolkit?label=&color=888) | the orchestrator, and no language of its own |
| [**spine-platform-swift**](https://github.com/iruirc/spine-platform-swift) | [![](https://img.shields.io/github/v/tag/iruirc/spine-platform-swift?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-platform-swift/tags) | ![](https://img.shields.io/github/license/iruirc/spine-platform-swift?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-platform-swift?label=&color=888) | Swift and Apple knowledge, nine agents, the manifest core dispatches through |
| [**spine-platform-kotlin**](https://github.com/iruirc/spine-platform-kotlin) | [![](https://img.shields.io/github/v/tag/iruirc/spine-platform-kotlin?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-platform-kotlin/tags) | ![](https://img.shields.io/github/license/iruirc/spine-platform-kotlin?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-platform-kotlin?label=&color=888) | Kotlin knowledge across Android, Compose Desktop, JVM servers and KMP |
| [**spine-driver-mobile**](https://github.com/iruirc/spine-driver-mobile) | [![](https://img.shields.io/github/v/tag/iruirc/spine-driver-mobile?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-driver-mobile/tags) | ![](https://img.shields.io/github/license/iruirc/spine-driver-mobile?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-driver-mobile?label=&color=888) | adapter declaring what the `mcp-devices` server drives, per surface |
| [**spine-driver-agent-device**](https://github.com/iruirc/spine-driver-agent-device) | [![](https://img.shields.io/github/v/tag/iruirc/spine-driver-agent-device?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-driver-agent-device/tags) | ![](https://img.shields.io/github/license/iruirc/spine-driver-agent-device?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-driver-agent-device?label=&color=888) | the same for `callstack/agent-device` |
| [**spine-marketplace**](https://github.com/iruirc/spine-marketplace) | [![](https://img.shields.io/github/v/tag/iruirc/spine-marketplace?sort=semver&label=&color=0969da)](https://github.com/iruirc/spine-marketplace/tags) | ![](https://img.shields.io/github/license/iruirc/spine-marketplace?label=&color=555) | ![](https://img.shields.io/github/last-commit/iruirc/spine-marketplace?label=&color=888) | the Claude and Codex catalogues users add; the Claude catalogue is the canonical roster |

Those badges read the remote, so they say what is **published**. `scripts/status.sh` reads this disk
and says what is **here** — the two disagree exactly while something is committed and not yet pushed,
which is the window `scripts/push.sh` closes.

It carries no version and no tags of its own: it releases the five above rather than itself. What
it keeps instead is `notes/`, where the body of every release it has written stays after the commit
that used it.

It lives outside all three because it must name all three. `spine-toolkit` cannot host it — its own
suite forbids core naming a sibling tree by filesystem path — and `spine-marketplace` is a public
catalogue, not a workshop.

## Layout it assumes

All repositories are siblings:

```
spine/
  spine-marketplace/
  spine-toolkit/
  spine-platform-swift/
  spine-ops/          <- here
```

`repos.json` declares that, and nothing else: **which checkout is where, and how each one verifies
itself**. Which plugins exist is not written here — it is read from the marketplace's own
`.claude-plugin/marketplace.json`. The Codex catalogue at `.agents/plugins/marketplace.json` is a
checked projection of that roster: exactly the plugins that ship a `.codex-plugin/plugin.json`,
each pointing at its Git repository. Both catalogues name each plugin's release tag as the source
`ref`, so users install what a release tagged, never `main`. `check.sh` holds the projection equal
to the checkouts, so it cannot become a second independent roster, and holds every `ref` in both
catalogues equal to the plugin's version.

The rules for running tests while working on these repositories are `WORKSPACE.md`. A Claude Code
session started in `spine/` loads them through `spine/CLAUDE.md`, a Codex session through
`spine/AGENTS.md`; both are outside git — see [New machine](#new-machine).

## First run on a machine

Clone all four as siblings; `repos.json` addresses the others relatively, so nothing else needs
configuring. `jq` and `python3` are the only requirements.

```
git clone git@github.com:iruirc/spine-ops.git
scripts/check.sh          # says at once whether the layout is right
```

## New machine

`leak-guard/` keeps what must not be public out of these repositories: git hooks that scan every commit,
message and tag before it is made or pushed, and the same scan inside `release.sh` and `push.sh`. It
reads a private stoplist from `spine-notes/leak-guard/stoplist.txt`, so `spine-notes` has to be cloned
too. Clone every repository from `repos.json`, the marketplace and `spine-notes` as siblings:

```
spine/
  spine-marketplace/
  spine-toolkit/
  spine-platform-swift/
  spine-ops/
  spine-notes/        <- holds leak-guard/stoplist.txt
```

Then install the hooks and confirm them, from `spine-ops`:

```
leak-guard/install-hooks.sh
leak-guard/install-hooks.sh --check
```

The first sets `core.hooksPath` in the local config of each public checkout — the plugins, the
marketplace and `spine-ops` — and never touches the global one or a hooks path somebody else set.
`--check` prints the state of each (`ok`, `missing`, `broken path`, `foreign`) and of the stoplist,
and exits 1 unless all are `ok`. Until they are, `release.sh` and `push.sh` refuse to run, and
`scripts/status.sh` shows the same table under `leak-guard:`.

Last, give Claude Code and Codex the working rules. `spine/` is not a repository, so the files that
bring `WORKSPACE.md` into every session started there do not come with any clone. From `spine/`:

```
printf '@spine-ops/WORKSPACE.md\n' >> CLAUDE.md
ln -s spine-ops/WORKSPACE.md AGENTS.md
```

`scripts/status.sh` says under `workspace:` whether they are there, one row each, `CLAUDE.md`
(`ok`, `missing`, `no import`) and `AGENTS.md` (`ok`, `missing`, `not a link`).

Then let the foundation suites run test files in parallel. `scripts/test-foundation.sh` runs one
file at a time, the `jobs=1` that each plugin commits in `dev.conf` at its root, and it needs GNU
`parallel` to run more. Say how many on this machine in `dev.local.conf` at the root of each plugin
checkout, which git ignores. From `spine/`:

```
brew install parallel
for r in spine-toolkit spine-platform-swift spine-platform-kotlin; do
  echo 'jobs=8' > "$r/dev.local.conf"
done
```

Pick the number for the machine. On 14 cores the toolkit's `all` went from about 21 minutes to under
4 at 14, with only about half the cores busy, so a value below the core count is likely to cost
little and leaves room for everything else; 14 is the only value measured. The resolution is the
environment variable for one run (`SPINE_TEST_JOBS` for `jobs`), then `dev.local.conf`, then
`dev.conf`, then the script's own default; `1` turns it off for one run:
`SPINE_TEST_JOBS=1 scripts/test-foundation.sh all`.

Kotlin has two more keys for this machine. When the JDK or the Android SDK is not where
`scripts/compile-snippets.sh` looks, add `java_home=/path/to/openjdk` or
`android_home=/path/to/android-sdk` to `spine-platform-kotlin/dev.local.conf`; `dev.conf` there
lists each key with the variables that override it.

`scripts/status.sh` shows `parallel` under `workspace:`, then a `dev` block for each plugin with one
row for each key its `dev.conf` declares: the value and where it came from, `env`, `local`,
`default` or `unset`. It says when `parallel` is there but no plugin has a `jobs` above 1 that
someone asked for.

## Commands

Every command takes `-h`. The two read-only ones take nothing else.

| | | |
|---|---|---|
| `scripts/status.sh` | — | one table: version, highest tag, branch, ahead/behind, tree, and unreleased commits; then the leak-guard hooks and stoplist, and whether `spine/CLAUDE.md` imports `WORKSPACE.md` and `spine/AGENTS.md` links it |
| `scripts/check.sh` | — | the invariants nobody was checking. Exit 0 clean, 1 on a breach — the one to run in a hook or before a release |
| `scripts/release.sh` | `<targets…> [--dry-run]` | bump, verify the bumped trees: only the tests of the files it rewrote when a green full run, or a green `verified` run chained to one, left a stamp of the tree, otherwise the full `verify`; commit, tag. Stops there. Exit 2 means the release notes are missing and names them. Refuses without the leak-guard hooks, and on notes that do not scan clean |
| `scripts/push.sh` | `[--dry-run]` | publish what release prepared: commits and every release tag origin lacks, nothing else. Scans all of it first and sends nothing if any repo fails |
| `scripts/test.sh` | — | the suite under `tests/`, `bats-core` required |

`tests/` covers the part of this repository where a wrong answer is silent — the semver arithmetic
that decides which version a release lands on, and the reading of tags it decides from. A textual
comparison would put `1.10.0` below `1.9.0` and refuse a release for not being above a version it is
plainly above; that is what the suite is for, not coverage. The same goes for the release itself,
run against throwaway repositories: that verification sees the version being tagged, that a failure
leaves every repository as it was, and that a push publishes release tags and no others.

Two files under `scripts/` are not commands:

- `lib.sh` — sourced by all four: the config, the roster, semver, the git guards. Never executed.
- `set-version.py` — rewrites `"version"` lines, and catalogue `"ref"` values, in place. A `jq`
  round-trip would reformat these manifests, and a release diff has to show the changed lines rather
  than a reflow; the edited file is checked as JSON, so an edit that lands outside its entry is
  refused unwritten. Called by `release.sh`; usable alone as
  `set-version.py FILE 1.4.0 [--plugin NAME | --floor NAME | --ref NAME]`, where `--floor` moves
  every quoted `"name": NAME, "version": ">=…"` to `>=1.4.0 <2`, and `--ref` moves the `"ref"` in
  that plugin's catalogue `source` to `1.4.0`.

## repos.json

```json
{
  "marketplace": { "path": "../spine-marketplace" },
  "checkouts": {
    "spine-toolkit": { "path": "../spine-toolkit", "verify": "scripts/test-foundation.sh",
                       "floor_files": ["docs/building-a-driver.md"] }
  }
}
```

`path` is relative to this repository. `verify` runs from the checkout's own root and must exit 0
for that plugin to be released; leave it out and the release says the plugin was not verified rather
than pretending it was. Which plugins exist is not written here — see above.

`verify_touched` runs from the checkout's root too, with the paths of the files the release
rewrote there — its host manifests and `floor_files`, relative to the checkout. It replaces `verify`
only when a green full run, or a green `scripts/test-foundation.sh verified` chained to one, left the
tree being released in the checkout's `.git/spine-verified-trees`. A full run passed that tree, or
a tree it differs from only by changes whose `changed` selection passed after it, and the release
changes nothing but those files. Leave it out and the release always runs `verify`. The stamp stands
in for `verify` only because `verify` is `scripts/test-foundation.sh`, the full `all`; a `verify` that adds other steps
must not declare `verify_touched`.

`floor_files` lists files, relative to the checkout, that quote the plugin's **own** version as a
dependency floor — `{ "name": "spine-toolkit", "version": ">=1.7.3 <2" }` in a reference copy for
the plugins that depend on it. The release moves every such line in the same commit as the version,
because a suite that holds them equal is red on a commit that moves one without the other. A listed
file that quotes no floor stops the release. It is not a platform's dependency on core: that floor
is raised by an ordinary commit when the platform starts to need a newer core, never by a release.

## Releasing

```
scripts/release.sh minor                        every repo with work since its last tag
scripts/release.sh minor spine-platform-swift=patch   same, one overridden
scripts/release.sh spine-toolkit=minor          only that one
scripts/release.sh spine-toolkit=1.3.0          an explicit version
scripts/release.sh minor --dry-run              the plan, the guards, and nothing else
```

The marketplace is never released alone and never skipped: any plugin bump rewrites its Claude
listing, so it goes along at the highest increment of the release unless
`marketplace=<kind|version>` says otherwise. Both catalogues name each plugin's release tag as the
source `ref`, and the release moves it with the version — in the Codex catalogue for the plugins that
ship a Codex manifest. `check.sh` validates both catalogues: the Codex roster, source URL and policy,
and every `ref` in both.
A version named outright is measured against the current one for its increment, so
`spine-toolkit=1.4.0` and `spine-toolkit=minor` reach the same marketplace version — how you spell a
release never changes where it lands.

**The release body of each plugin is a file**, `notes/<plugin>-<version>.md`. Its path depends on the
version, which the increment only decides at run time — so the first run prints the plan and the
paths, and the second one releases. That file becomes the commit body, and since no repository in
this family keeps a CHANGELOG, `notes/` is the only place these accumulate.

Before touching anything, a release refuses a repository that is not on `main`, has a dirty tree, or
sits behind its remote. Then it works in three steps:

1. **Stage** — every plugin's version and `floor_files`, the marketplace listing, and the plugin's
   source `ref` in both catalogues are edited in the working trees. Nothing is committed yet. The
   version moves in `.claude-plugin/plugin.json` and, for a plugin that ships to Codex too, in
   `.codex-plugin/plugin.json`.
2. **Verify** — each plugin's own `verify` runs on its staged tree, so what passes is the tree that
   gets tagged. A plugin whose tree a green full run, or a `verified` run chained to one, stamped runs its `verify_touched` on the
   rewritten files instead; the `verified:` block, printed before staging and in a dry run, says
   which plugin takes which path. A failure prints the tail of its output and keeps the full log.
3. **Commit and tag** — only once every plugin has passed.

Any failure in the first two steps reverts every staged edit in every repository and commits
nothing. A release nobody tested is the thing this exists to prevent, and a verification run on the
version before the bump tests something else.

Pushing is separate. A tag on the remote is not withdrawn quietly, which is also why `push.sh` sends
only release tags — a version whose commit is `chore: release <version>` on `main` — and every one
origin lacks, so releases cut between two pushes are not left behind. Any other local tag stays
local. It pushes plugin repositories before the marketplace, so the tags both catalogues name are on
origin before the catalogues are; and before sending anything it refuses a catalogue entry with no
`ref`, or whose `ref` is neither on origin nor among the tags this push sends. A plugin whose origin
it cannot reach is refused under that name, not as a missing tag.
