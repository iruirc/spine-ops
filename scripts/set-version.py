#!/usr/bin/env python3
"""Set a version in a plugin or marketplace manifest, in place, line by line.

A jq round-trip would rewrite the whole file: these manifests keep one-line
objects (`"owner": { "name": "..." }`) that json.dumps splits, and a release
diff has to show one changed line, not a reformat.

  set-version.py FILE NEW                 # the top-level "version"
  set-version.py FILE NEW --plugin NAME   # the "version" inside that plugin's entry
  set-version.py FILE NEW --floor NAME    # every quoted `"name": NAME, "version": ">=…"` floor
  set-version.py FILE NEW --ref NAME      # the "ref" in that plugin's catalogue source
"""
import copy
import json
import re
import sys

VERSION_LINE = re.compile(r'^(\s*"version"\s*:\s*")([^"]*)(".*)$')
NAME_LINE = re.compile(r'^\s*"name"\s*:')
REF = re.compile(r'("ref"\s*:\s*")([^"]*)(")')


def take(args, flag):
    if flag not in args:
        return None
    i = args.index(flag)
    value = args[i + 1]
    del args[i:i + 2]
    return value


def expected_after(text, plugin, key, new):
    """The document the edit must produce, or None when it has no such field.

    The line walk finds an entry by its "name" line and stops at the next one,
    which is only right while "name" comes first. Comparing the parsed result
    against this catches an edit that landed anywhere else.
    """
    doc = copy.deepcopy(json.loads(text))
    if plugin is None:
        target = doc
    else:
        entries = [e for e in doc.get("plugins", []) if isinstance(e, dict) and e.get("name") == plugin]
        if len(entries) != 1:
            return None
        target = entries[0]
    if key == "ref":
        target = target.get("source")
        if not isinstance(target, dict):
            return None
    if key not in target:
        return None
    target[key] = new
    return doc


def write_checked(path, before, lines, plugin, key, new):
    after = "".join(lines)
    if json.loads(after) != expected_after(before, plugin, key, new):
        where = "the entry for %r" % plugin if plugin is not None else "the top level"
        print("error: the edit did not land in %s of %s — nothing was written" % (where, path), file=sys.stderr)
        return 1
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(after)
    return 0


def entry_start(lines, name):
    """Index of the line after the entry's own "name" line, or -1."""
    marker = re.compile(r'^\s*"name"\s*:\s*"%s"' % re.escape(name))
    return next((i + 1 for i, l in enumerate(lines) if marker.match(l)), -1)


def set_ref(path, lines, name, new):
    start = entry_start(lines, name)
    if start <= 0:
        print("error: no plugin entry named %r in %s" % (name, path), file=sys.stderr)
        return 1
    for i in range(start, len(lines)):
        # The next entry's name ends this one: past it, a ref belongs to someone else.
        if NAME_LINE.match(lines[i]):
            break
        m = REF.search(lines[i])
        if m:
            if m.group(2) == new:
                print("error: %s is already at %s" % (path, new), file=sys.stderr)
                return 1
            before = "".join(lines)
            lines[i] = lines[i][:m.start(2)] + new + lines[i][m.end(2):]
            return write_checked(path, before, lines, name, "ref", new)
    print("error: no ref found in the entry for %r in %s" % (name, path), file=sys.stderr)
    return 1


def set_floors(path, lines, name, new):
    semver = re.match(r'^(\d+)\.\d+\.\d+$', new)
    if not semver:
        print("error: %r is not a semver" % new, file=sys.stderr)
        return 2
    quoted = re.compile(r'("name"\s*:\s*"%s"\s*,\s*"version"\s*:\s*")>=[^"]*(")' % re.escape(name))
    # A floor admits every later release of the major it names, and nothing past it.
    bound = ">=%s <%d" % (new, int(semver.group(1)) + 1)
    count = 0
    for i, line in enumerate(lines):
        lines[i], n = quoted.subn(lambda m: m.group(1) + bound + m.group(2), line)
        count += n
    if count == 0:
        print("error: no floor for %r in %s" % (name, path), file=sys.stderr)
        return 1
    with open(path, "w", encoding="utf-8") as fh:
        fh.writelines(lines)
    return 0


def main() -> int:
    args = sys.argv[1:]
    plugin = take(args, "--plugin")
    floor = take(args, "--floor")
    ref = take(args, "--ref")
    if len(args) != 2 or sum(x is not None for x in (plugin, floor, ref)) > 1:
        print(__doc__, file=sys.stderr)
        return 2
    path, new = args

    with open(path, encoding="utf-8") as fh:
        lines = fh.readlines()

    if floor is not None:
        return set_floors(path, lines, floor, new)
    if ref is not None:
        return set_ref(path, lines, ref, new)

    start = 0
    if plugin is not None:
        start = entry_start(lines, plugin)
        if start <= 0:
            print("error: no plugin entry named %r in %s" % (plugin, path), file=sys.stderr)
            return 1

    for i in range(start, len(lines)):
        # The next entry's name ends this one: past it, a version belongs to someone else.
        if plugin is not None and NAME_LINE.match(lines[i]):
            break
        m = VERSION_LINE.match(lines[i])
        if m:
            if m.group(2) == new:
                print("error: %s is already at %s" % (path, new), file=sys.stderr)
                return 1
            before = "".join(lines)
            lines[i] = "%s%s%s\n" % (m.group(1), new, m.group(3))
            return write_checked(path, before, lines, plugin, "version", new)

    where = "the entry for %r in %s" % (plugin, path) if plugin is not None else path
    print("error: no version line found in %s" % where, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
