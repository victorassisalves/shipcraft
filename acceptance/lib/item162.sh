# Item 162: the acceptance/local status goes to origin's repository, and no instruction under
# acceptance/ points at files outside this repository (docs/spec/item-162.md).
item162_langs() { echo core; }
item162_cases() { for c in forms refused insteadof post no-origin gh-fails run-sh pointers; do echo "v1-162.$c"; done; }

item162_repo() { # item162_repo <dir> [origin url]: a fresh repository, with that origin when given
  mkdir -p "$1" && git -C "$1" init -q . || fail 'fixture repository'
  [ $# -lt 2 ] || git -C "$1" remote add origin "$2" || fail 'fixture origin'
}
item162_is() { # item162_is <url> <expected>: the tool prints <expected> and exits 0
  local d out rc
  d=$(mktemp -d "$CW/r162.XXXXXX") || return 1
  item162_repo "$d" "$1"
  out=$(python3 "$ACEITE/tools/origin_repo.py" "$d" 2>/dev/null); rc=$?
  [ "$rc" = 0 ] && [ "$out" = "$2" ] || { echo "$1: rc $rc, printed '$out', want '$2'"; return 1; }
}
item162_no() { # item162_no <dir>: the tool prints nothing and exits 1
  local out rc
  out=$(python3 "$ACEITE/tools/origin_repo.py" "$1" 2>/dev/null); rc=$?
  [ "$rc" = 1 ] && [ -z "$out" ] || { echo "$1: rc $rc, printed '$out'"; return 1; }
}
item162_no_url() { # item162_no_url <url>
  local d; d=$(mktemp -d "$CW/r162.XXXXXX") || return 1
  item162_repo "$d" "$1"; item162_no "$d" || { echo "for $1"; return 1; }
}

item162_post() { # item162_post <exit code of the fake gh> <owner/repo>: runs local_status.py, output $CW/post162.out
  mkdir -p "$CW/gh162" || fail 'fixture folder'
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\nexit %s\n' "$CW/gh162/args" "$1" > "$CW/gh162/gh"
  chmod +x "$CW/gh162/gh" || fail 'fixture gh'
  python3 "$ACEITE/tools/local_status.py" "$CW/gh162/gh" 0123456789abcdef0123456789abcdef01234567 12 34 "$2" > "$CW/post162.out" 2>&1
  POSTRC=$?
}

item162_case() {
  local c=${CASE#v1-162.} u
  EXPECT="item 162: $c"
  case "$c" in
    forms)
      for u in https://github.com/acme/proj https://github.com/acme/proj.git https://github.com/acme/proj/ \
          https://user@GitHub.com:443/acme/proj.git http://github.com/acme/proj ssh://git@github.com/acme/proj.git \
          ssh://git@github.com:22/acme/proj git://github.com/acme/proj.git git@github.com:acme/proj.git github.com:acme/proj; do
        chk "$u gives acme/proj" item162_is "$u" acme/proj
      done
      chk 'names with dots, dashes and underscores' item162_is git@github.com:a.b-c_d/e.f-g_h.git a.b-c_d/e.f-g_h ;;
    refused)
      item162_repo "$CW/noorigin"
      chk 'no origin' item162_no "$CW/noorigin"
      mkdir -p "$CW/plain" || fail 'fixture folder'
      chk 'not a repository' item162_no "$CW/plain"
      for u in https://gitlab.com/acme/proj.git https://github.com.evil.example/acme/proj https://github.com/acme \
          https://github.com/acme/proj/extra git@github.com:acme/proj/extra.git; do
        chk "$u is refused" item162_no_url "$u"
      done ;;
    insteadof)
      item162_repo "$CW/alias" gh:acme/proj
      git -C "$CW/alias" config url.git@github.com:.insteadOf gh: || fail 'fixture insteadOf'
      chk 'the rewritten origin gives acme/proj' eq "$(python3 "$ACEITE/tools/origin_repo.py" "$CW/alias")" acme/proj ;;
    post)
      item162_post 0 acme/proj
      chk 'it exits 0' eq "$POSTRC" 0
      chk 'it prints nothing' eq "$(cat "$CW/post162.out")" ''
      chk 'gh gets the status call for origin on github.com' eq "$(cat "$CW/gh162/args")" "api
--hostname
github.com
repos/acme/proj/statuses/0123456789abcdef0123456789abcdef01234567
-f
state=success
-f
context=acceptance/local
-f
description=12/12 local, 34 s" ;;
    no-origin)
      item162_post 0 ''
      chk 'it exits 0' eq "$POSTRC" 0
      chk 'it says why' eq "$(cat "$CW/post162.out")" 'run.sh: warning: acceptance/local status was not published (origin is not a GitHub repository).'
      chk 'gh is not called' test ! -e "$CW/gh162/args" ;;
    gh-fails)
      item162_post 1 acme/proj
      chk 'it exits 0' eq "$POSTRC" 0
      chk 'it keeps the warning' eq "$(cat "$CW/post162.out")" 'run.sh: warning: acceptance/local status was not published (gh failed or commit unavailable).' ;;
    run-sh)
      chk 'run.sh names no other repository' sh -c "! grep -E -q 'shipcraft-v2|repos/victorassisalves' '$ACEITE/run.sh'"
      chk 'run.sh reads origin through the tool' grep -F -q 'tools/origin_repo.py' "$ACEITE/run.sh"
      chk 'run.sh posts through local_status.py' grep -F -q 'tools/local_status.py' "$ACEITE/run.sh" ;;
    pointers)
      chk 'no pointer to private files under acceptance/' sh -c "! grep -r -l -E 'shipcraft-v2/process|process/item-flow\.md' '$ACEITE' | grep -v '/lib/item162\.sh\$'" ;;
  esac
  pass
}
