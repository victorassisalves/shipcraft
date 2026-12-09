# Item 163: public CLI; expected on text is a one-line transform of fixture init output.
item163_langs() { echo core; }
item163_cases() {
 local c
 for c in status-on status-default status-wrong-string status-wrong-types status-symlink status-refusal status-late-error \
 block-machine block-npx block-pnpm off-control block-off block-old145 block-edited claude \
 status-current status-other-on status-other-off status-other-local \
 brief-machine brief-npx brief-replace brief-old brief-off brief-edited brief-default-control brief-unreadable brief-write-fail late-claude late-brief \
 export uninstall uninstall-dry export-control red-control forms-control io-control reader-forms init-wrong docs; do echo "v1-163.$c"; done
}
item163_case() {
 EXPECT="item 163: ${CASE#v1-163.}"
 v1_start
 must_accept 'green start contract' cmd "$PY" - "${CASE#v1-163.}" "$(command -v shipcraft)" "$CW" "$CB" "$ACEITE" <<'PY163'
import ast,json,os,re,shlex,shutil,stat,subprocess,sys
from pathlib import Path
case,binary,cw,cb,acceptance=sys.argv[1:]
binary=str(Path(binary).resolve());cw,cb,acceptance=map(Path,(cw,cb,acceptance))
realgit=shutil.which('git')
def load(number,names,namespace):
 source=(acceptance/f'lib/item{number}.sh').read_text().split(f"<<'PY{number}'\n",1)[1].split(f'\nPY{number}',1)[0]
 for node in ast.parse(source).body:
  if isinstance(node,ast.FunctionDef) and node.name in names:
   exec(compile(ast.Module(body=[node],type_ignores=[]),f'item{number} fixture','exec'),namespace)
  elif isinstance(node,ast.Assign) and all(isinstance(t,ast.Name) and t.id in names for t in node.targets):
   exec(compile(ast.Module(body=[node],type_ignores=[]),f'item{number} fixture','exec'),namespace)
 return namespace
load(146,{'put','run','ok','git','commit','install','fresh','init','pnpm','proxy'},globals())
ON_PREFIX=b'- The GREEN session starts beside the RED, not after it (this project sets `[roles] green_start = "beside-red"` in `.shipcraft.toml`; the exception to `only then implement` and to the same checkout above): once the change\'s setup is committed, the session the user talks to records that commit (the one the RED starts from) and starts the GREEN in a new worktree outside this checkout (`git worktree add --detach <path> <commit>`), given the change and the interface alone, never the RED\'s tests. The GREEN may prepare that worktree as the project does (install dependencies, build), never linking it to this checkout; it changes no submodule, commits nothing, and ends with a report of each reading it had to choose. The join waits until the GREEN session has ended, the RED commit is on this branch with the recorded commit as its parent, and this checkout has no other change; otherwise it stops, is told to the user, and the GREEN starts from the RED commit. The session lays the GREEN\'s work over the RED commit: in the GREEN\'s worktree, `git add -A`, then a look at what is staged, unstaging what is not part of the change (environments, build output, notes); then `git diff --cached --binary --no-renames <recorded commit> -- . \':(exclude,literal)<path>\'` with one exclude for each key of `files` in the lock the RED commit added (`shipcraft status` names it under open locks; at those paths the RED\'s file stays), applied here with `git apply --3way` when it is not empty. A conflict at a path the lock does not list (a stub the RED committed, say) is left marked for the GREEN to resolve; a lock that cannot be read, a change in a submodule, or any other failure stops the join and is told to the user, with both checkouts kept. Then the GREEN (the same session where your tool can continue it, otherwise a new GREEN session given the change, the interface and its report), given the RED\'s report too, works in this checkout: it prepares this checkout as the project does (install, build), and where a reading of the RED\'s differs from its own, the locked tests decide; it may change anything the open lock does not protect (product code, dependencies and their lockfiles, config), never a locked file, runs the locked tests, then commits. Its worktree belongs to this change: once the GREEN\'s commit is on this branch and nothing left in the worktree is still needed (work the join dropped at a locked path included), remove it (`git worktree remove --force <path>`); otherwise keep it and tell the user. A GREEN that cannot be started beside the RED, one the user is given a command to start included, starts from the RED commit as without this setting. '
ON_BRIEF=b'- Start beside the RED (this project sets `[roles] green_start = "beside-red"`): in your own worktree at the commit the RED starts from, from the change and the interface your prompt fixes alone; read no test the RED writes, write down each reading you had to choose, and commit nothing. Once your work is laid over the RED commit, continue there with the lines below. If your prompt says you start from the RED commit, start there.\n'
AGENTS=Path('AGENTS.md'); GREEN=Path('.shipcraft/briefs/green.md'); RED=Path('.shipcraft/briefs/red.md'); CONFIG=Path('.shipcraft.toml')
START=b'shipcraft: green start: beside the RED ([roles] green_start = "beside-red")'
OTHER=b'shipcraft: AGENTS.md block: written for the other [roles] green_start; run `shipcraft init` to update it'
CURRENT=b'shipcraft: AGENTS.md block: current'
BRIEF_DIFF=b"shipcraft: .shipcraft/briefs/green.md differs from this version's, kept: compare it with docs/spec.md"
BRIEF_NOTICE=b'shipcraft: .shipcraft/briefs/green.md was not updated for [roles] green_start = "beside-red"; the AGENTS.md block wins where they disagree'
INVOCATIONS = {'machine': b'shipcraft', 'npx': b'npx -- shipcraft', 'pnpm': b'pnpm exec shipcraft'}

def on_block(off, mode='machine'):
 # The off fixture is already in the project's form. Apply item 150's
 # command substitution to the new machine-form prefix only.
 prefix = ON_PREFIX.replace(b'`shipcraft ', b'`' + INVOCATIONS[mode] + b' ')
 lines=off.splitlines(keepends=True)
 return b''.join(prefix+line[line.index(b'A test it finds wrong is reported back with the reason.'):] if line.startswith(b'- The GREEN session starts from that commit') else line for line in lines)
def on_brief(off):return off.replace(b'- Start from the RED commit.\n',ON_BRIEF)
def setting(value):
 # The key is committed by hand, never written by init; each case changes it with no lock open.
 data=CONFIG.read_text();data=re.sub(r'(?m)^green_start = .*\n','',data)
 if value is not None:data=data.replace('[roles]\n','[roles]\ngreen_start = '+value+'\n',1)
 put(CONFIG,data);commit('set green_start163')
def status(call=None):return run(call or binary,'status')
def ready(out):return next(l for l in out.splitlines() if l.startswith(b'shipcraft: ready. Commit '))
def stamp(body,version):return re.sub(rb'<!-- written by shipcraft [^\n]+ -->\n$',b'<!-- written by shipcraft '+version+b' -->\n',body)
root,tools,call,base=fresh('project163')
# Never contact GitHub, including the last status step. Log its exact arguments for controls.
put(tools/'gh','#!'+sys.executable+'\nimport json,sys\nfrom pathlib import Path\np=Path('+repr(str(cw/'gh163.calls'))+')\nwith p.open("a") as f:f.write(json.dumps(sys.argv[1:])+"\\n")\nprint("offline163",file=sys.stderr)\nraise SystemExit(1)\n',0o755)
init(binary);off=AGENTS.read_bytes();off_green=GREEN.read_bytes();off_red=RED.read_bytes();config_before=CONFIG.read_bytes()
commit('install163')
if case=='status-on':
 setting('"beside-red"');p=status();lines=p.stdout.splitlines();i=next(i for i,l in enumerate(lines) if l.startswith(b'shipcraft: roles:'))
 assert p.returncode==0 and lines[i+1]==START and lines.count(START)==1,p.stdout
 assert b'shipcraft: could not read branch protection (offline163): use `shipcraft merge` as the gate' in lines
 assert [json.loads(l) for l in (cw/'gh163.calls').read_text().splitlines()]==[['api','repos/{owner}/{repo}/branches/main/protection']]
elif case=='status-default':
 a=status();setting('"after-red"');b=status()
 assert a.returncode==b.returncode==0 and a.stdout==b.stdout and b'green start:' not in b.stdout
 assert [json.loads(l) for l in (cw/'gh163.calls').read_text().splitlines()]==[['api','repos/{owner}/{repo}/branches/main/protection']]*2 and b'offline163' in b.stdout
elif case=='status-wrong-string':
 setting('"parallel"');p=status();expected=b'shipcraft: [roles] green_start = "parallel" is not "after-red" or "beside-red"; read as "after-red"';lines=p.stdout.splitlines();i=next(i for i,l in enumerate(lines) if l.startswith(b'shipcraft: roles:'))
 assert p.returncode==0 and lines[i+1]==expected and lines.count(expected)==1,p.stdout
 out=init(binary);lines=out.splitlines();i=next(i for i,l in enumerate(lines) if b'AGENTS.md' in l)
 assert lines[i-1]==expected and lines.count(expected)==1 and AGENTS.read_bytes()==off,out
elif case=='status-wrong-types':
 for value in ('true','3','[1, 2]','{ mode = "beside-red" }'):
  setting(value);expected=('shipcraft: [roles] green_start = '+value+' is not "after-red" or "beside-red"; read as "after-red"').encode();p=status();lines=p.stdout.splitlines();i=next(i for i,l in enumerate(lines) if l.startswith(b'shipcraft: roles:'))
  assert p.returncode==0 and lines[i+1]==expected and lines.count(expected)==1,p.stdout
  out=init(binary);lines=out.splitlines();i=next(i for i,l in enumerate(lines) if b'AGENTS.md' in l)
  assert lines[i-1]==expected and lines.count(expected)==1 and AGENTS.read_bytes()==off,out
elif case=='status-symlink':
 setting('"beside-red"');CONFIG.rename('actual-config');CONFIG.symlink_to('actual-config');p=status()
 assert p.returncode==0 and START in p.stdout.splitlines() and CONFIG.is_symlink(),p.stdout
elif case=='status-refusal':
 setting('"parallel"');put(CONFIG,CONFIG.read_text()+'\n[build]\ncommand = 3\n');p=status()
 assert p.returncode==1 and b'green_start' not in p.stdout+p.stderr and b'green start:' not in p.stdout,p.stdout+p.stderr
 # Existing init refusal comes first too, even with a syntactically valid wrong setting.
 put(CONFIG,b'green_start = [\n');p=run(binary,'init')
 assert p.returncode==1 and b'read as "after-red"' not in p.stdout and b'AGENTS.md' not in p.stdout,p.stdout+p.stderr
elif case=='status-late-error':
 setting('"beside-red"');folder=Path('.shipcraft/locks');folder.chmod(0)
 try:p=status()
 finally:folder.chmod(0o755)
 assert p.returncode==2 and START in p.stdout.splitlines() and b'shipcraft: error:' in p.stderr,p.stdout+p.stderr
elif case=='block-machine':
 setting('"beside-red"');cfg=CONFIG.read_bytes();put(AGENTS,b'prefix163\r\n\x00\n'+off+b'suffix163',0o751);out=init(binary)
 assert AGENTS.read_bytes()==b'prefix163\r\n\x00\n'+on_block(off)+b'suffix163' and stat.S_IMODE(AGENTS.stat().st_mode)==0o751,'replace exactly one line, preserving all surrounding bytes and mode'
 assert b'shipcraft: replaced the shipcraft block in AGENTS.md' in out.splitlines() and CONFIG.read_bytes()==cfg
elif case=='block-npx':
 AGENTS.unlink();GREEN.unlink();init(call);local_off=AGENTS.read_bytes();setting('"beside-red"');init(call)
 assert AGENTS.read_bytes()==on_block(local_off, 'npx') and b'`npx -- shipcraft status`' in AGENTS.read_bytes(),'npx one-line replacement'
elif case=='block-pnpm':
 pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n');AGENTS.unlink();init(call);local_off=AGENTS.read_bytes();setting('"beside-red"');init(call)
 assert AGENTS.read_bytes()==on_block(local_off, 'pnpm') and b'`pnpm exec shipcraft status`' in AGENTS.read_bytes(),'pnpm one-line replacement'
elif case=='off-control':
 assert b'- The GREEN session starts from that commit' in off and b'green_start' not in config_before
 out=init(binary);assert AGENTS.read_bytes()==off and GREEN.read_bytes()==off_green and RED.read_bytes()==off_red and b'it differs from this version' not in out
 setting('"after-red"');cfg=CONFIG.read_bytes();out=init(binary)
 assert CONFIG.read_bytes()==cfg and AGENTS.read_bytes()==off and GREEN.read_bytes()==off_green and RED.read_bytes()==off_red and b'green start:' not in out
elif case=='block-off':
 for mode in ('machine','npx','pnpm'):
  root,tools,call,base=fresh('block-off163-'+mode)
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  target=binary if mode=='machine' else call;init(target);body=AGENTS.read_bytes();commit('install163')
  for value in ('"after-red"',None):
   put(AGENTS,on_block(body, mode));setting(value);out=init(target)
   assert AGENTS.read_bytes()==body and b'shipcraft: replaced the shipcraft block in AGENTS.md' in out.splitlines(),out
elif case=='block-old145':
 f85=load(85,{'OLD84','ROOT_LINE','CLEANUP','NEW','variant'},{});f142=load(142,{'NEW_LINE','PIN'},{'f85':f85});f145=load(145,{'BLOCK_LINE','CURRENT'},{'f142':f142})
 put(AGENTS,f145['CURRENT']);setting('"beside-red"');init(binary)
 assert AGENTS.read_bytes()==on_block(off),'historical item145 block upgrades directly to on'
elif case=='block-edited':
 edited=on_block(off).replace(b'TDD with a lock',b'TDD with a custom lock',1);put(AGENTS,edited);setting('"beside-red"');out=init(binary)
 assert AGENTS.read_bytes()==edited and b"shipcraft: AGENTS.md already has the shipcraft block, kept; it differs from this version's: edit it by hand to match docs/spec.md" in out.splitlines()
elif case=='claude':
 for mode in ('machine', 'npx', 'pnpm'):
  root,tools,call,base=fresh('claude163-'+mode)
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  target=binary if mode=='machine' else call
  init(target);body=AGENTS.read_bytes();commit('install163')
  setting('"beside-red"')
  put(tools/'claude','#!/bin/sh\nexit 79\n',0o755)
  put(AGENTS,on_block(body, mode));out=init(target)
  assert Path('CLAUDE.md').is_file() and Path('CLAUDE.md').read_bytes()==b'<!-- shipcraft -->\nShipcraft workflow (required): @AGENTS.md\n<!-- /shipcraft -->\n' and b'CLAUDE.md' in ready(out),out
elif case=='status-current':
 setting('"beside-red"');put(AGENTS,on_block(off));before=AGENTS.read_bytes();p=status()
 assert p.returncode==0 and CURRENT in p.stdout.splitlines() and AGENTS.read_bytes()==before,p.stdout
elif case=='status-other-on':
 setting('"beside-red"');p=status();assert p.returncode==0 and OTHER in p.stdout.splitlines(),p.stdout
elif case=='status-other-off':
 put(AGENTS,on_block(off));p=status();assert p.returncode==0 and OTHER in p.stdout.splitlines(),p.stdout
elif case=='status-other-local':
 AGENTS.unlink();init(call);local_off=AGENTS.read_bytes();setting('"beside-red"');p=status(call)
 assert p.returncode==0 and OTHER.replace(b'`shipcraft init`',b'`npx -- shipcraft init`') in p.stdout.splitlines(),p.stdout
 pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n');put(AGENTS,on_block(local_off, 'npx'));setting(None);p=status(call)
 assert p.returncode==0 and OTHER.replace(b'`shipcraft init`',b'`pnpm exec shipcraft init`') in p.stdout.splitlines(),p.stdout
elif case=='brief-machine':
 setting('"beside-red"');GREEN.unlink();RED.unlink();out=init(binary)
 assert GREEN.read_bytes()==on_brief(off_green) and RED.read_bytes()==off_red and b'.shipcraft/briefs/green.md' in ready(out),'fresh on brief changes exactly one line'
elif case=='brief-npx':
 GREEN.unlink();RED.unlink();init(call);local_green=GREEN.read_bytes();local_red=RED.read_bytes();GREEN.unlink();RED.unlink();setting('"beside-red"');init(call)
 assert GREEN.read_bytes()==on_brief(local_green) and RED.read_bytes()==local_red,'npx fresh brief'
elif case=='brief-replace':
 setting('"beside-red"');GREEN.chmod(0o751);old_inode=GREEN.stat().st_ino;out=init(binary)
 assert GREEN.read_bytes()==on_brief(off_green) and stat.S_IMODE(GREEN.stat().st_mode)==0o751 and GREEN.stat().st_ino!=old_inode,'atomic replacement preserves mode'
 assert b'.shipcraft/briefs/green.md' in ready(out) and RED.read_bytes()==off_red
 # Equal on brief is kept silently, including inode and closing list.
 old_inode=GREEN.stat().st_ino;out=init(binary)
 assert GREEN.stat().st_ino==old_inode and BRIEF_DIFF not in out.splitlines() and b'.shipcraft/briefs/green.md' not in ready(out)
elif case=='brief-old':
 for version in (b'2.86.0',b'custom old version'):
  put(GREEN,stamp(off_green,version));setting('"beside-red"');out=init(binary)
  assert GREEN.read_bytes()==on_brief(off_green) and b'.shipcraft/briefs/green.md' in ready(out),out
elif case=='brief-off':
 for value in (None,'"after-red"'):
  put(GREEN,stamp(on_brief(off_green),b'2.86.0'));setting(value);out=init(binary)
  assert GREEN.read_bytes()==off_green and b'.shipcraft/briefs/green.md' in ready(out),out
elif case=='brief-edited':
 for body in (off_green+b'edited163\n',on_brief(off_green)+b'edited163\n'):
  put(GREEN,body);setting('"beside-red"');out=init(binary);lines=out.splitlines()
  assert GREEN.read_bytes()==body and BRIEF_DIFF in lines and lines[lines.index(BRIEF_DIFF)+1]==BRIEF_NOTICE and lines.count(BRIEF_NOTICE)==1,out
  assert b'.shipcraft/briefs/green.md' not in ready(out)
elif case=='brief-default-control':
 body=stamp(off_green,b'2.86.0');put(GREEN,body);out=init(binary)
 assert GREEN.read_bytes()==body and BRIEF_DIFF in out.splitlines() and BRIEF_NOTICE not in out.splitlines() and b'.shipcraft/briefs/green.md' not in ready(out)
elif case=='brief-unreadable':
 setting('"beside-red"');GREEN.unlink();GREEN.mkdir();out=init(binary)
 assert GREEN.is_dir() and b'shipcraft: .shipcraft/briefs/green.md could not be read, kept' in out.splitlines() and BRIEF_NOTICE not in out.splitlines()
 assert AGENTS.read_bytes()==on_block(off),'unreadable brief never undoes on block'
elif case=='brief-write-fail':
 setting('"beside-red"');GREEN.parent.chmod(0o555)
 try:out=init(binary)
 finally:GREEN.parent.chmod(0o755)
 assert GREEN.read_bytes()==off_green and b'shipcraft: .shipcraft/briefs/green.md not written: ' in out and BRIEF_NOTICE not in out.splitlines(),out
 assert AGENTS.read_bytes()==on_block(off) and CONFIG.is_file(),'failed replacement keeps init'
elif case=='late-claude':
 setting('"beside-red"');put(tools/'claude','#!/bin/sh\nexit 79\n',0o755);p=Path('CLAUDE.md');p.unlink(missing_ok=True);p.mkdir();put(p/'keep','keep163');out=init(binary)
 assert (p/'keep').read_text()=='keep163' and b'CLAUDE.md' in out and AGENTS.read_bytes()==on_block(off) and GREEN.read_bytes()==on_brief(off_green),'later CLAUDE write failure keeps block and brief'
elif case=='late-brief':
 setting('"beside-red"');shutil.rmtree('.shipcraft/briefs');put('.shipcraft/briefs','blocked163');out=init(binary)
 assert b'shipcraft: .shipcraft/briefs not written: ' in out and AGENTS.read_bytes()==on_block(off) and CONFIG.is_file(),'later brief-folder failure keeps block'
elif case=='export':
 for mode in ('machine','npx','pnpm'):
  root,tools,call,base=fresh('export163-'+mode)
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  init(binary if mode=='machine' else call);body=AGENTS.read_bytes();commit('install export163');git('checkout','-qb','contribution163');put(AGENTS,b'# Own163\n\n'+on_block(body, mode),0o751);put('value','1\n');commit('contribution163');before=git('status','--porcelain');head=git('rev-parse','HEAD');p=run(binary,'export','--base',base,'clean163')
  assert p.returncode==0 and run(realgit,'show','clean163:AGENTS.md').stdout==b'# Own163\n' and git('show','clean163:value')=='1',p.stdout+p.stderr
  assert git('status','--porcelain')==before and git('rev-parse','HEAD')==head and git('ls-tree','clean163','AGENTS.md').startswith('100755 blob ')
  git('branch','blocked163/child',base);trace=cw/('export-tip-'+mode);proxy(f"if 'update-ref' in a and 'refs/heads/blocked163' in a:\n Path({str(trace)!r}).write_text(a[a.index('refs/heads/blocked163')+1])")
  p=run(binary,'export','--base',base,'blocked163')
  assert p.returncode==2 and b'shipcraft: error:' in p.stderr and run(realgit,'show',trace.read_text()+':AGENTS.md').stdout==b'# Own163\n',p.stdout+p.stderr
  assert git('status','--porcelain')==before and git('rev-parse','HEAD')==head
elif case=='uninstall':
 for mode in ('machine','npx','pnpm'):
  root,tools,call,base=fresh('uninstall163-'+mode)
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  init(binary if mode=='machine' else call);body=AGENTS.read_bytes();put(AGENTS,b'# Own163\n\n'+on_block(body, mode),0o751);p=run(binary,'uninstall')
  assert p.returncode==0 and AGENTS.read_bytes()==b'# Own163\n' and stat.S_IMODE(AGENTS.stat().st_mode)==0o751,p.stdout+p.stderr
  backups=list(Path('.git/shipcraft/uninstalled').rglob('AGENTS.md'))
  assert len(backups)==1 and backups[0].read_bytes()==b'# Own163\n\n'+on_block(body, mode),'backup exact on-block bytes'
 # Partial completion: failure copying a later brief does not restore the removed on block.
 root,tools,call,base=fresh('uninstall-late163');init(binary);body=AGENTS.read_bytes();put(AGENTS,on_block(body));put(RED,b'R'*65536)
 import resource,signal
 load(143,{'file_limit'},globals());p=run(binary,'uninstall',preexec_fn=file_limit)
 assert p.returncode==2 and not AGENTS.exists() and CONFIG.is_file() and RED.read_bytes()==b'R'*65536 and b'commit the removal:' not in p.stdout,p.stdout+p.stderr
 backups=list(Path('.git/shipcraft/uninstalled').rglob('AGENTS.md'));assert len(backups)==1 and backups[0].read_bytes()==on_block(body)
elif case=='uninstall-dry':
 for mode in ('machine','npx','pnpm'):
  root,tools,call,base=fresh('dry163-'+mode)
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  init(binary if mode=='machine' else call);body=AGENTS.read_bytes();put(AGENTS,on_block(body, mode));before=AGENTS.read_bytes();p=run(binary,'uninstall','--dry-run')
  assert p.returncode==0 and b'shipcraft: would remove AGENTS.md' in p.stdout.splitlines() and AGENTS.read_bytes()==before and CONFIG.is_file(),p.stdout
elif case=='export-control':
 git('checkout','-qb','contribution163');put(AGENTS,b'# Export control163\n\n'+off);put('value','1\n');commit('control163');p=run(binary,'export','--base',base,'control163')
 assert p.returncode==0 and git('show','control163:AGENTS.md')=='# Export control163' and git('show','control163:value')=='1',p.stdout+p.stderr
 git('branch','blocked163/child',base);trace=cw/'export-control-tip';proxy(f"if 'update-ref' in a and 'refs/heads/blocked163' in a:\n Path({str(trace)!r}).write_text(a[a.index('refs/heads/blocked163')+1])")
 p=run(binary,'export','--base',base,'blocked163')
 assert p.returncode==2 and run(realgit,'show',trace.read_text()+':AGENTS.md').stdout==b'# Export control163\n' and git('show',trace.read_text()+':value')=='1',p.stdout+p.stderr
elif case=='red-control':
 setting('"beside-red"');git('checkout','-qb','change163');put('tests/new.case','1\n');p=run(binary,'red','--all');locks=list(Path('.shipcraft/locks').glob('*.json'))
 assert p.returncode==0 and len(locks)==1 and any('tests/new.case' in c for c in json.loads(locks[0].read_text())['failing_at_red']),p.stdout+p.stderr
 assert b'shipcraft: next: the GREEN, in a new session (' in p.stdout and b'green_start' not in p.stdout,p.stdout
elif case=='forms-control':
 # Each path has a unique form witness; unknown/kept blocks cannot satisfy this control.
 for mode in ('machine','npx','pnpm'):
  AGENTS.unlink();target=binary if mode=='machine' else call
  if mode=='pnpm':pnpm();put('pnpm-lock.yaml','lockfileVersion: 9.0\n')
  init(target);body=AGENTS.read_bytes();text=(b'`shipcraft red --redo`' if mode=='machine' else b'`npx -- shipcraft red --redo`' if mode=='npx' else b'`pnpm exec shipcraft red --redo`')
  assert text in body and b'- The GREEN session starts from that commit' in body and b'green_start' not in body
  transformed=on_block(body, mode);old=next(l for l in body.splitlines(keepends=True) if l.startswith(b'- The GREEN session starts from that commit'));new=next(l for l in transformed.splitlines(keepends=True) if l.startswith(b'- The GREEN session starts beside'))
  assert transformed.replace(new,old)==body and new.endswith(old[old.index(b'A test it finds wrong is reported back with the reason.'):])
  expected_status = {
   'machine': b'`shipcraft status`',
   'npx': b'`npx -- shipcraft status`',
   'pnpm': b'`pnpm exec shipcraft status`',
  }
  assert new.count(expected_status[mode]) == 1
  assert all(command not in new for name, command in expected_status.items() if name != mode)
  assert new.replace(expected_status[mode], b'`shipcraft status`', 1).startswith(ON_PREFIX)
  assert on_brief(off_green).replace(ON_BRIEF,b'- Start from the RED commit.\n')==off_green
elif case=='io-control':
 # Off-setting witnesses for each new failure fixture, before testing the new on text.
 GREEN.unlink();GREEN.mkdir();out=init(binary)
 assert GREEN.is_dir() and b'shipcraft: .shipcraft/briefs/green.md could not be read, kept' in out.splitlines() and AGENTS.read_bytes()==off
 GREEN.rmdir();put(GREEN,off_green);GREEN.parent.chmod(0o555)
 try:out=init(binary)
 finally:GREEN.parent.chmod(0o755)
 assert GREEN.read_bytes()==off_green and b'.shipcraft/briefs/green.md' not in ready(out) and AGENTS.read_bytes()==off
 folder=Path('.shipcraft/locks');folder.chmod(0)
 try:p=status()
 finally:folder.chmod(0o755)
 assert p.returncode==2 and b'list .shipcraft/locks:' in p.stderr and b'green start:' not in p.stdout
 put(tools/'claude','#!/bin/sh\nexit 79\n',0o755);p=Path('CLAUDE.md');p.unlink(missing_ok=True);p.mkdir();put(p/'keep','keep163');out=init(binary)
 assert (p/'keep').read_text()=='keep163' and b'shipcraft: CLAUDE.md is not a regular file, kept;' in out and AGENTS.read_bytes()==off
 shutil.rmtree('.shipcraft/briefs');put('.shipcraft/briefs','blocked163');out=init(binary)
 assert b'shipcraft: .shipcraft/briefs not written: ' in out and Path('.shipcraft/briefs').read_text()=='blocked163' and AGENTS.read_bytes()==off
 # Existing off block proves the partial-uninstall fixture through its exact removal/backup witness.
 root,tools,call,base=fresh('io-uninstall163');init(binary);body=AGENTS.read_bytes();put(RED,b'R'*65536)
 import resource,signal
 load(143,{'file_limit'},globals());p=run(binary,'uninstall',preexec_fn=file_limit)
 assert p.returncode==2 and not AGENTS.exists() and CONFIG.is_file() and RED.read_bytes()==b'R'*65536,p.stdout+p.stderr
 backups=list(Path('.git/shipcraft/uninstalled').rglob('AGENTS.md'));assert len(backups)==1 and backups[0].read_bytes()==body
elif case=='reader-forms':
 for value in ("'beside-red' # literal with comment", '"""beside-red"""'):
  setting(value);p=status();assert p.returncode==0 and START in p.stdout.splitlines(),p.stdout
 # CRLF and a dotted key are TOML, not a line scanner's bespoke syntax.
 setting(None);body=re.sub(r'(?ms)^\[roles\]\n.*?(?=^\[|\Z)','',CONFIG.read_text());put(CONFIG,('roles.green_start = "beside-red"\nroles.review = "codex"\n'+body).replace('\n','\r\n'));p=status()
 assert p.returncode==0 and START in p.stdout.splitlines(),p.stdout
elif case=='init-wrong':
 for value in ('"parallel"','true','3','[1, 2]','{ mode = "beside-red" }'):
  setting(value);expected=('shipcraft: [roles] green_start = '+value+' is not "after-red" or "beside-red"; read as "after-red"').encode();cfg=CONFIG.read_bytes();out=init(binary);lines=out.splitlines();i=next(i for i,l in enumerate(lines) if b'AGENTS.md' in l)
  assert lines[i-1]==expected and lines.count(expected)==1 and AGENTS.read_bytes()==off and CONFIG.read_bytes()==cfg,out
elif case=='docs':
 s=(acceptance.parent/'docs/spec.md').read_text();row='| `[roles] green_start` | Where the GREEN session starts: `after-red` (from the RED commit) or `beside-red` (beside the RED, in its own worktree, joined to the RED commit; item 163). Read by `init` and `status` only. | `after-red` |'
 assert row in s and s.index('| `[roles] red`, `[roles] green`')<s.index(row)<s.index('| `[review] spec`')
 lines=s.splitlines();i=next(i for i,l in enumerate(lines) if '](spec/item-145.md)' in l);assert lines[i+1]=='- [The GREEN can start beside the RED, per project, off by default (item 163)](spec/item-163.md)'
else:raise AssertionError('unrouted '+case)
PY163
 pass
}
