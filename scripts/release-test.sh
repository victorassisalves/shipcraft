#!/usr/bin/env bash
# Tests scripts/release.sh against a fake repository, a fake gh and fake publish scripts.
# usage: scripts/release-test.sh    (prints one line per case; exits 1 on any failure)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/release-test.XXXXXX"); trap 'rm -rf "$T"' EXIT
bad=0
setup() { # setup <case>: a clean repo on main at origin/main, version 9.9.9
  C="$T/$1"; mkdir -p "$C/bin" "$C/out"
  git init -q --bare "$C/origin.git"
  git init -q -b main "$C/repo" && cd "$C/repo" || exit 2
  mkdir -p nucleo release && printf '[package]\nversion = "9.9.9"\n' > nucleo/Cargo.toml
  printf '#!/bin/sh\necho "publish $*" >> "%s/calls"\nexit ${FAKE_PUBLISH_RC:-0}\n' "$C" > release/publish.sh
  printf '#!/bin/sh\necho "npm $*" >> "%s/calls"\n' "$C" > release/npm.sh
  chmod +x release/*.sh
  git add -A && git -c user.name=t -c user.email=t@t commit -q -m init
  git remote add origin "$C/origin.git" && git push -q -u origin main
  # Fake gh: `run list` prints the next line of $C/gh-script (the last line repeats); "FAIL" exits 1.
  cat > "$C/bin/gh" <<GH
#!/bin/sh
case "\$1 \$2" in
  "run list") n=\$(cat "$C/n" 2>/dev/null || echo 1); line=\$(sed -n "\${n}p" "$C/gh-script")
    [ -n "\$line" ] && echo \$((n + 1)) > "$C/n" || line=\$(tail -1 "$C/gh-script")
    [ "\$line" = FAIL ] && { echo "error connecting to api.github.com" >&2; exit 1; }
    echo "\$line" ;;
  "release view") [ -f "$C/released" ] ;;
esac
GH
  chmod +x "$C/bin/gh"
}
run() { # run: starts the release and waits for a final status; FROM and SELF call it as `cd FROM; SELF`
  # NOREPO=1 leaves SC_RELEASE_REPO_DIR unset, so the script picks its own checkout.
  (cd "${FROM:-$PWD}" && if [ -n "${NOREPO:-}" ]; then unset SC_RELEASE_REPO_DIR; else export SC_RELEASE_REPO_DIR="$C/repo"; fi \
    && PATH="$C/bin:$PATH" SC_RELEASE_OUT="$C/out" SC_RELEASE_POLL=1 \
    SC_RELEASE_STUCK=2 SC_RELEASE_LIMIT="${LIMIT:-20}" SC_RELEASE_NOTIFY=0 "${SELF:-$HERE/release.sh}" 9.9.9) > "$C/start" 2>&1
  grep -q '^release.sh: started' "$C/start" || return 0
  for _ in $(seq 1 40); do
    case "$(tail -1 "$C/out/release-9.9.9.status" 2>/dev/null)" in done|failed:*) return;; esac; sleep 1
  done
}
check() { # check <case> <what> <condition...>
  if "${@:3}"; then echo "ok   $1: $2"; else echo "FAIL $1: $2"; bad=1; fi
}
last() { tail -1 "$C/out/release-9.9.9.status"; }

setup green; printf '7 in_progress \n7 completed success\n' > "$C/gh-script"; run
check green "status is done" [ "$(last)" = done ]
check green "publish then npm, with --local-build" [ "$(cat "$C/calls")" = "publish 9.9.9 --local-build
npm 9.9.9" ]

# 2.61.0: called as `scripts/release.sh` from the repository root, the detached child exec'd that
# relative path after cd'ing to the release repository, failed silently, and the status stayed on waiting.
setup relative; printf '7 completed success\n' > "$C/gh-script"; FROM="$HERE/.." SELF=scripts/release.sh run
check relative "a relative call still publishes" [ "$(last)" = done ]

# Item 162: with no SC_RELEASE_REPO_DIR, the script releases the checkout that holds it.
setup default-repo; echo '7 completed success' > "$C/gh-script"
mkdir -p "$C/repo/scripts" && cp "$HERE/release.sh" "$C/repo/scripts/release.sh"
(cd "$C/repo" && git add -A && git -c user.name=t -c user.email=t@t commit -qm scripts && git push -q)
FROM="$T" SELF="$C/repo/scripts/release.sh" NOREPO=1 run
check default-repo "releases the checkout that holds it" [ "$(last)" = done ]
check default-repo "publish then npm" [ "$(cat "$C/calls" 2>/dev/null)" = "publish 9.9.9 --local-build
npm 9.9.9" ]

# Review of PR 206: a relative SC_RELEASE_REPO_DIR still reaches the repository after detaching.
setup relative-repo; echo '7 completed success' > "$C/gh-script"
(cd "$C" && PATH="$C/bin:$PATH" SC_RELEASE_REPO_DIR=repo SC_RELEASE_OUT="$C/out" SC_RELEASE_POLL=1 SC_RELEASE_STUCK=2 \
  SC_RELEASE_LIMIT=20 SC_RELEASE_NOTIFY=0 "$HERE/release.sh" 9.9.9) > "$C/start" 2>&1
for _ in $(seq 1 40); do case "$(tail -1 "$C/out/release-9.9.9.status" 2>/dev/null)" in done|failed:*) break;; esac; sleep 1; done
check relative-repo "a relative repository override publishes" [ "$(last)" = done ]

setup red; echo '7 completed failure' > "$C/gh-script"; run
check red "status says failed" grep -q '^failed: push battery run 7 ended failure' "$C/out/release-9.9.9.status"
check red "nothing published" [ ! -e "$C/calls" ]

setup flaky; printf 'FAIL\nFAIL\nFAIL\nFAIL\n7 completed success\n' > "$C/gh-script"; run
check flaky "said stuck while gh failed" grep -q '^stuck: gh failing' "$C/out/release-9.9.9.status"
check flaky "published once gh came back" [ "$(last)" = done ]

setup down; echo FAIL > "$C/gh-script"; LIMIT=5 run
check down "gives up at the limit" grep -q '^failed: no green push battery' "$C/out/release-9.9.9.status"
check down "nothing published" [ ! -e "$C/calls" ]

setup norun; printf 'null null null\nnull null null\nnull null null\n7 completed success\n' > "$C/gh-script"; run
check norun "said stuck with no run" grep -q '^stuck: no push run' "$C/out/release-9.9.9.status"
check norun "published when the run showed up" [ "$(last)" = done ]

setup already; echo '7 completed success' > "$C/gh-script"; touch "$C/released"; run
check already "skips publish, runs npm" [ "$(cat "$C/calls")" = "npm 9.9.9" ]

setup pubfail; echo '7 completed success' > "$C/gh-script"; FAKE_PUBLISH_RC=3 run
check pubfail "publish failure stops before npm" [ "$(cat "$C/calls")" = "publish 9.9.9 --local-build" ]
check pubfail "status says failed" grep -q '^failed: release/publish.sh exited' "$C/out/release-9.9.9.status"

setup dirty; echo x > "$C/repo/stray"; run
check dirty "refuses uncommitted changes" grep -q 'uncommitted changes' "$C/start"
check dirty "nothing started" [ ! -e "$C/out/release-9.9.9.status" ]

setup version; printf '[package]\nversion = "9.9.8"\n' > "$C/repo/nucleo/Cargo.toml"; (cd "$C/repo" && git -c user.name=t -c user.email=t@t commit -qam v && git push -q); run
check version "refuses a version that is not in Cargo.toml" grep -q 'is not at 9.9.9' "$C/start"

setup twice; echo '7 in_progress ' > "$C/gh-script"
PATH="$C/bin:$PATH" SC_RELEASE_REPO_DIR="$C/repo" SC_RELEASE_OUT="$C/out" SC_RELEASE_POLL=1 SC_RELEASE_LIMIT=6 SC_RELEASE_NOTIFY=0 "$HERE/release.sh" 9.9.9 >/dev/null 2>&1
second=$(PATH="$C/bin:$PATH" SC_RELEASE_REPO_DIR="$C/repo" SC_RELEASE_OUT="$C/out" "$HERE/release.sh" 9.9.9 2>&1)
check twice "a second start is refused while one runs" [ "${second#*already under way}" != "$second" ]
sleep 8
exit $bad
