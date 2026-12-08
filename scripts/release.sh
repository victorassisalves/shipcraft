#!/usr/bin/env bash
# Releases a version without a session staying awake (since 2026-11-16).
# Waits for the acceptance.yml push run of the merge commit on main; when it is green, runs
# release/publish.sh <v> --local-build (item 106 reuses that battery) and then release/npm.sh <v>.
#
# usage: scripts/release.sh <version>     detaches at once; prints the log and status paths
#        scripts/release.sh --status <version>
# It releases the checkout that holds it (SC_RELEASE_REPO_DIR overrides that).
#
# Result: the last line of ~/.cache/sc2-release/release-<v>.status is one of
#   waiting ...   stuck ...   publishing   published-github   done   failed: <why>
# A failing `gh` counts as "not yet"; after 10 min of nothing but failures it writes `stuck`, shows a
# macOS notification and keeps trying, saying so again every 10 min. It never publishes on a red run.
# Why: 2.55.0 waited 6 h behind a waiter that got only connection errors and told nobody.
# Revert: delete this file and run the two release commands by hand.
set -u
# Absolute, before any cd: the detached child re-runs this file from the release repository (2.61.0:
# a relative $0 made that exec fail silently, leaving an empty log and a status stuck on waiting).
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
REPO_DIR="${SC_RELEASE_REPO_DIR:-$(git -C "$(dirname "$SELF")" rev-parse --show-toplevel 2>/dev/null)}"
OUT="${SC_RELEASE_OUT:-$HOME/.cache/sc2-release}"
POLL="${SC_RELEASE_POLL:-60}"          # seconds between looks
STUCK="${SC_RELEASE_STUCK:-600}"       # seconds of only failures (or no run) before saying so
LIMIT="${SC_RELEASE_LIMIT:-10800}"     # seconds before giving up waiting

die() { echo "release.sh: $*" >&2; exit 2; }
if [ "${1:-}" = --status ]; then
  [ $# -eq 2 ] || die "usage: scripts/release.sh --status <version>"
  tail -1 "$OUT/release-${2#v}.status" 2>/dev/null || die "no status for ${2#v} in $OUT"
  exit 0
fi
[ $# -eq 1 ] || die "usage: scripts/release.sh <version>"
V="${1#v}"
printf '%s\n' "$V" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "version '$1' is not X.Y.Z"
LOG="$OUT/release-$V.log"; STATUS="$OUT/release-$V.status"

if [ "${SC_RELEASE_CHILD:-}" != 1 ]; then
  # Checks that need no network run before detaching, so a wrong call fails in front of the caller.
  [ -n "$REPO_DIR" ] && cd "$REPO_DIR" || die "no repository at ${REPO_DIR:-the folder of $SELF}"
  REPO_DIR=$(pwd -P) # absolute, for the detached child, which starts in this folder
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "$REPO_DIR is not on main"
  [ -z "$(git status --porcelain)" ] || die "$REPO_DIR has uncommitted changes"
  git fetch -q origin main || die "git fetch failed; nothing started"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "local main is not origin/main; pull first"
  grep -q "^version = \"$V\"$" nucleo/Cargo.toml || die "nucleo/Cargo.toml is not at $V"
  if [ -f "$STATUS" ]; then
    case "$(tail -1 "$STATUS")" in
      done|failed:*) ;;
      *) die "a release of $V is already under way (see $STATUS); delete that file if it is dead" ;;
    esac
  fi
  mkdir -p "$OUT" && : > "$LOG" && echo "waiting for the push battery of $(git rev-parse --short HEAD)" > "$STATUS"
  # macOS has no setsid; perl gives the child its own session, so a session restart does not kill it.
  SC_RELEASE_CHILD=1 SC_RELEASE_REPO_DIR="$REPO_DIR" nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "release.sh: cannot start the child: $!\n"' "$SELF" "$V" >> "$LOG" 2>&1 < /dev/null &
  echo "release.sh: started for $V at $(git rev-parse --short HEAD)"
  echo "  log:    $LOG"
  echo "  status: $STATUS"
  exit 0
fi

say() { echo "$*" >> "$STATUS"; echo "$(date +%H:%M:%S) $*"; }
tell() { # a macOS notification; never fatal
  [ "${SC_RELEASE_NOTIFY:-1}" = 1 ] || return 0
  osascript -e "display notification \"$1\" with title \"Shipcraft release $V\"" >/dev/null 2>&1 || true
}
fail() { say "failed: $*"; tell "failed: $*"; exit 1; }

[ -n "$REPO_DIR" ] && cd "$REPO_DIR" || fail "no repository at $REPO_DIR"
SHA=$(git rev-parse HEAD)
start=$(date +%s); last_ok=$start; last_told=0
while :; do
  now=$(date +%s)
  [ $((now - start)) -lt "$LIMIT" ] || fail "no green push battery of $SHA after $((LIMIT / 60)) min"
  row=$(gh run list --workflow acceptance.yml --branch main --commit "$SHA" --event push -L 1 \
        --json databaseId,status,conclusion --jq '.[0] | "\(.databaseId) \(.status) \(.conclusion)"' 2>>"$LOG")
  rc=$?
  if [ $rc -eq 0 ] && [ -n "$row" ] && [ "$row" != "null null null" ]; then
    last_ok=$now
    set -- $row; id=$1; st=$2; concl=${3:-}
    if [ "$st" = completed ]; then
      [ "$concl" = success ] || fail "push battery run $id ended $concl; nothing published"
      say "push battery run $id is green"
      break
    fi
    echo "$(date +%H:%M:%S) run $id: $st"
  elif [ $((now - last_ok)) -ge "$STUCK" ] && [ $((now - last_told)) -ge "$STUCK" ]; then
    why="gh failing"; [ $rc -eq 0 ] && why="no push run of this commit yet"
    say "stuck: $why for $(((now - last_ok) / 60)) min; still trying"
    tell "stuck: $why for $(((now - last_ok) / 60)) min"
    last_told=$now
  fi
  sleep "$POLL"
done

if gh release view "v$V" >/dev/null 2>&1; then
  say "published-github (v$V was already there)"
else
  say publishing
  release/publish.sh "$V" --local-build || fail "release/publish.sh exited $?; see $LOG"
  say published-github
fi
release/npm.sh "$V" || fail "release/npm.sh exited $?; the GitHub release is out, npm is not; see $LOG"
say done
tell "published on GitHub and npm"
