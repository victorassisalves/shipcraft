#!/usr/bin/env bash
# Since 2026-11-10: print the branch's product lines against a limit before `shipcraft pr`.
# A line, never a refusal: it always exits 0 once it has counted.
# Product lines = added + deleted lines against the merge base with origin's default branch,
# without tests, docs, Markdown, JSON, lockfiles and images.
# usage, from the item's worktree: scripts/pr-size.sh [limit]
# The limit: the argument, else PR_SIZE_LIMIT, else `warn_lines` in .shipcraft.toml, else 500 (the
# value `shipcraft init` writes since 2.56.0). Was a fixed 400 until 2026-12-03.
# Shipcraft 2.53.0 and later print this line in the PR body themselves (`report` counts it since 2.56.0),
# so this wrapper is only for a project on an older binary.
# Revert: stop calling it.
set -euo pipefail
toml_limit=$(sed -n 's/^[[:space:]]*warn_lines[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' .shipcraft.toml 2>/dev/null | head -n 1 || true)
limit=${1:-${PR_SIZE_LIMIT:-${toml_limit:-500}}}
base_ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD || echo origin/main)
base=$(git merge-base HEAD "$base_ref")
lines=$(git -c core.quotePath=false diff --numstat --no-renames "$base" HEAD |
  { grep -Ev $'\t''(.*(\.test\.|\.spec\.).*|(.*/)?(__tests__|test|tests|docs)/.*|.*\.(md|json|svg|png|jpg|webp)|(.*/)?(pnpm-lock\.yaml|package-lock\.json|Cargo\.lock))$' || true; } |
  awk '$1 != "-" { n += $1 + $2 } END { print n + 0 }')
echo "pr size: $lines product lines against a limit of $limit (tests, docs, JSON, lockfiles and images not counted)"
if [ "$lines" -gt "$limit" ]; then
  echo "pr size: above the limit. If the spec can ship in working slices, open the first slice as its own PR and keep the rest for the next; otherwise go ahead and say why in the PR body."
fi
