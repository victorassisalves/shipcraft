#!/usr/bin/env bash
# Since 2026-11-07: `shipcraft pr`, then `shipcraft merge` as soon as pr exits 0.
# merge keeps its whole gate (both statuses at the head, --match-head-commit).
# usage, from the item's worktree: scripts/pr-merge.sh [--title <t>] [--body <file>]
# Revert: run the two commands by hand.
set -euo pipefail
log=$(mktemp "${TMPDIR:-/tmp}/pr-merge.XXXXXX")
shipcraft pr "$@" | tee "$log"
n=$(grep -o 'PR #[0-9]*' "$log" | head -1 | tr -dc 0-9)
[ -n "$n" ] || { echo "pr-merge.sh: no PR number in shipcraft pr's output" >&2; exit 2; }
shipcraft merge "$n"
rm -f "$log"
