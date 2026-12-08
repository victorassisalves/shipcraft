#!/bin/sh
# Merge origin/main into the current item branch (item/<N>) of this repository.
# Run from the item's worktree. Resolves by script only the version lines of
# nucleo/Cargo.toml, nucleo/Cargo.lock and package.json (keeping this branch's
# version); any other conflict stops for a hand resolution. Then checks that the
# merge removed no line of docs/spec.md or docs/spec/ other than the §11 version sentence.
# Since 2026-10-31 (after item 82's merge dropped item 81's section).
# usage, from the item's worktree: scripts/merge-main.sh
set -eu
git fetch -q origin
if git merge --no-edit origin/main >/dev/null 2>&1; then
  echo "merge-main: merged cleanly"
else
  for f in $(git diff --name-only --diff-filter=U); do
    case "$f" in
      nucleo/Cargo.toml|nucleo/Cargo.lock|package.json)
        python3 -I - "$f" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
pat = re.compile(r'<<<<<<< HEAD\n(.*?)\n=======\n(.*?)\n>>>>>>> origin/main', re.S)
for ours, theirs in pat.findall(s):
    for side in (ours, theirs):
        if not re.fullmatch(r'\s*("?version"?\s*[=:]\s*"[0-9.]+",?)', side):
            sys.exit(f"merge-main: {p}: a conflict that is not a version line; resolve by hand")
s = pat.sub(lambda m: m.group(1), s)
open(p, 'w').write(s)
PY
        git add -- "$f" ;;
      *) echo "merge-main: $f has conflicts; resolve by hand (never by a content heuristic), then rerun the check below" >&2
         exit 1 ;;
    esac
  done
  git commit -q --no-edit
  echo "merge-main: merged, version lines kept from this branch"
fi
# The check: lines of docs/spec.md and docs/spec/ that this branch removes relative to main.
# Only the file headers (--- a/<path>, --- /dev/null) are left out: a removed line starting with -- is content.
removed=$(git diff origin/main...HEAD -- docs/spec.md docs/spec/ | grep '^-' | grep -v -E '^--- (a/|/dev/null$)' | grep -v 'This contract is \*\*' || true)
if [ -n "$removed" ]; then
  echo "merge-main: spec lines removed relative to main (outside the version sentence); do not push until each is this item's own:" >&2
  printf '%s\n' "$removed" | cut -c1-160 >&2
  exit 1
fi
echo "merge-main: spec check passed (no line of another item removed)"
