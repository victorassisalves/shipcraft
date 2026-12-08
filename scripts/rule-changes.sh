#!/usr/bin/env bash
# Since 2026-11-10: list the rule files and exception lists the branch changes, for the PR body.
# A report, never a refusal: it always exits 0 once it has compared.
# Rule files come from .shipcraft/rule-files when the repo has it (one glob per line; "list <glob>"
# marks an exception list whose entries are counted; # starts a comment), else from the defaults below.
# In the globs, * also matches /, so "*boundar*.test.*" finds the file in any folder.
# The defaults leave out names that are rules in one repo and product in another (guard tests, CI
# workflows): they were measured as false alarms; a project lists its own in .shipcraft/rule-files.
# usage, from the item's worktree: scripts/rule-changes.sh [base] [head]   (default: merge base with
# origin's default branch, and HEAD). Paste its output in the PR body.
# Revert: stop calling it.
set -euo pipefail

defaults='
*architecture*.test.*
*architecture-lints.*
*boundar*.test.*
*parity*.test.*
*check-files.*
*check-truth.*
*content-out-of-git.test.*
*.eslintrc*
*eslint.config.*
*biome.json*
*.dependency-cruiser*
*tsconfig*.json
.shipcraft.toml
.shipcraft/config.toml
list .gitleaksignore
list *.semgrepignore
list .eslintignore
'
config=$(git rev-parse --show-toplevel)/.shipcraft/rule-files
if [ -f "$config" ]; then rules=$(cat "$config"); else rules=$defaults; fi

head_ref=${2:-HEAD}
if [ -n "${1:-}" ]; then
  base=$1
else
  base_ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD || echo origin/main)
  base=$(git merge-base "$head_ref" "$base_ref")
fi

# kind of a path: "list", "rule" or "" (not a rule file)
kind_of() {
  local path=$1 line pattern
  while IFS= read -r line; do
    line=${line%%#*}
    line=${line#"${line%%[![:space:]]*}"}
    line=${line%"${line##*[![:space:]]}"}
    [ -z "$line" ] && continue
    if [[ $line == "list "* ]]; then
      pattern=${line#list }
      # shellcheck disable=SC2053
      if [[ $path == $pattern ]]; then echo list; return; fi
    else
      # shellcheck disable=SC2053
      if [[ $path == $line ]]; then echo rule; return; fi
    fi
  done <<< "$rules"
  echo ""
}

# entries of an exception list at a commit: lines that are not blank and not comments
entries() {
  git show "$1:$2" 2>/dev/null | grep -Evc '^[[:space:]]*(#|$)' || true
}

report=""
other=0
while IFS=$'\t' read -r added deleted path; do
  [ -z "$path" ] && continue
  kind=$(kind_of "$path")
  if [ -z "$kind" ]; then other=$((other + 1)); continue; fi
  if [ "$kind" = list ]; then
    before=$(entries "$base" "$path"); after=$(entries "$head_ref" "$path")
    if [ "$after" -gt "$before" ]; then change="grew from $before to $after entries"
    elif [ "$after" -lt "$before" ]; then change="shrank from $before to $after entries"
    else change="same number of entries ($after)"; fi
    report+="- exception list \`$path\`: $change"$'\n'
  else
    report+="- rule file \`$path\`: +$added -$deleted"$'\n'
  fi
done < <(git -c core.quotePath=false diff --no-renames --numstat "$base" "$head_ref")

echo "rule changes:"
if [ -z "$report" ]; then
  echo "- no rule file or exception list changed"
  exit 0
fi
printf '%s' "$report"
if [ "$other" -gt 0 ]; then
  echo "- mixed with $other other files: say in the PR body why each rule change is needed, and whether it loosens a rule (a loosening may also go in a PR of its own)"
else
  echo "- only rule files in this PR"
fi
