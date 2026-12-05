# Item 158: known-limit wording through the public captured reviewer brief.
item158_langs() { echo core; }
item158_cases() {
  local c
  for c in brief-off brief-after brief-beside brief-review control-notes control-changes control-publish-notes control-publish-changes; do
    echo "v1-158.$c"
  done
}
item158_case() {
  local c=${CASE#v1-158.} ci=off kind=pr after=false docs=product envcase=no mode=approve publish=no beside=false wording=no
  EXPECT="item 158: $c"
  case "$c" in
    brief-off) wording=yes ;;
    brief-after) wording=yes;ci=github;after=true ;;
    brief-beside) wording=yes;ci=github;beside=true ;;
    brief-review) wording=yes;kind=review ;;
    control-notes) ;;
    control-changes) mode=changes ;;
    control-publish-notes) publish=yes ;;
    control-publish-changes) mode=changes;publish=yes ;;
    *) fail 'harness: unknown item 158 case' ;;
  esac
  v1_start codex
  CFGS="execution|ci|\"$ci\"
execution|review|\"local\"
review|spec|\"docs/spec-produto.md\""
  if [ "$beside" = true ]; then CFGS="$CFGS
review|after|\"push\""; fi
  pr_main
  pr_feature
  # The configured spec changes only at HEAD. It is read via review's public input,
  # never by a test opening a built-in product brief.
  printf 'SPEC158-HEAD\n## Known limits\nLIMIT158: supported empty input may lose data.\n' > docs/spec-produto.md
  pr_commit 'docs: head known limit158'
  HEADSHA=$(head_rev);printf '%s\n' "$HEADSHA" > "$ST/sha"
  seed_ok "$HEADSHA" shipcraft/ci
  # Retain the common agent capture/output-file protocol, changing only its body.
  "$PY" - "$CB/codex" "$c" <<'STUB158'
from pathlib import Path
import json,sys
p=Path(sys.argv[1]);s=p.read_text()
old='    body = "REVIEW-BODY-MARKER-3a9: nothing to point out beyond the above.\\n"'
body='## Notes\nNOTE158-'+sys.argv[2]+': LIMIT158 is a known limit in the head spec, even though data can be lost. It should not stay a limit.\n'
assert s.count(old)==1,'fixture: common reviewer body assignment'
p.write_text(s.replace(old,'    body = '+json.dumps(body)))
STUB158
  rev_cfg "$mode"
  [ "$publish" != yes ] || i82_publish_fail
  i63_run
  cp "$OUT" "$CW/output158"
  must_accept 'item 158 public observations' cmd "$PY" - "$c" "$ST" "$CB" "$CW/output158" "$RC" "$HEADSHA" "$after" "$beside" "$wording" <<'PY158'
import json,sys
from pathlib import Path
case,st,cb,out,rc,sha,after,beside,wording=sys.argv[1:];st=Path(st);cb=Path(cb);rc=int(rc)
calls=[json.loads(s) for s in (st/'reviewer.calls.jsonl').read_text().splitlines()]
rows=[json.loads(s) for s in Path('.git/shipcraft/runs.jsonl').read_text().splitlines() if json.loads(s).get('layer')=='review']
comments=(st/'comments.jsonl').read_text() if (st/'comments.jsonl').exists() else ''
statuses=[json.loads(s)['state'] for s in (st/'statuses.jsonl').read_text().splitlines() if json.loads(s).get('context')=='shipcraft/review'] if (st/'statuses.jsonl').exists() else []
assert len(calls)==len(rows)==1,(calls,rows)
briefs=[v for k,v in calls[0]['files'].items() if k.endswith('/brief.md')]
assert len(briefs)==1,briefs
brief=briefs[0];row=rows[0]
assert row['after_green_ci'] is (after=='true') and row['beside_ci'] is (beside=='true'),row
assert row.get('diff_sha256') and row.get('text_sha256') and not row.get('reused',False),row
assert not Path(calls[0]['cwd']).exists(),'review worktree cleanup'
# Inspect just the spec payload, so its occurrence in the raw diff does not count twice.
spec=brief.split('## The spec of the project\n\n',1)[1].split('\n## The diff\n',1)[0]
assert spec.count('SPEC158-HEAD\n## Known limits\nLIMIT158: supported empty input may lose data.\n')==1,spec
assert 'SPEC-MARKER-5e1' not in spec,spec
note='NOTE158-'+case+': LIMIT158 is a known limit in the head spec, even though data can be lost. It should not stay a limit.'
if case in ('brief-off','brief-after','brief-beside','brief-review'):
 assert rc==0 and row['result']=='passed',(rc,Path(out).read_text(),row)
 if case=='brief-review':assert not statuses and not comments,(statuses,comments)
 else:assert statuses==['pending','success'],statuses
 if case=='brief-off':assert 'Record passed/total.' in brief,brief
 elif case=='brief-after':assert 'CI is green at this commit ('+sha[:7]+')' in brief,brief
 elif case=='brief-beside':assert 'CI is running at this commit ('+sha[:7]+')' in brief,brief
 elif case=='brief-review':assert 'Record passed/total.' in brief and note in Path(out).read_text(),brief
 p=('A defect the spec names as a known limit is a note, never Blocking, whatever its risk:\n'
    "the spec's author accepted it. Say in the note if you think it should not stay a limit.\n")
 section=brief.split('## Rules for a Blocking item\n',1)[1].split('## Review format (your final message)\n',1)[0]
 assert brief.count(p)==1,('known-limit paragraph must occur exactly once',brief.count(p))
 assert "the project's suite runs is reachable.\n\n"+p+'\nA failing test of the battery' in section,section
 end=('After you reproduce a Blocking item, keep going: check the rest of the diff against the\n'
      'spec and the intent, and list every Blocking item you reproduce, not only the first.\n'
      'Blocking: <n> counts all of them.\n')
 assert section.endswith(end+'\n') and section.count(end)==1,section
elif case=='control-notes':
 assert rc==0 and statuses==['pending','success'] and row['result']=='passed',(rc,statuses,row)
 assert note in comments and '## Notes' in comments,comments
elif case=='control-changes':
 assert rc==1 and statuses==['pending','failure'],(rc,statuses)
 assert row['result']=='refused' and row['code']=='changes-requested',row
 assert note in comments and 'REVIEW-FINDING-MARKER-77c' in comments and 'Blocking: 2' in comments,comments
elif case=='control-publish-notes':
 assert rc==2 and (cb/'publish82-failed').exists() and statuses==['pending'],(rc,statuses)
 assert row['result']=='passed' and not comments,(row,comments)
elif case=='control-publish-changes':
 assert rc==2 and (cb/'publish82-failed').exists() and statuses==['pending'],(rc,statuses)
 assert row['result']=='refused' and row['code']=='changes-requested' and not comments,(row,comments)
else:raise AssertionError('unrouted '+case)
PY158
  pass
}
