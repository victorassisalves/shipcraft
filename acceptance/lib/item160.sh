# Item160: public phase/status/init; real local Git and item146's offline runner.
item160_langs() { echo core; }
item160_cases() {
 local c
 for c in control-fixture control-status control-repair red-ok green-ok blocked-red blocked-green wrong-test unknown-test arguments text-arguments unborn handoff-read handoff-encoding handoff-empty-limit handoff-shape handoff-normalize red-facts green-facts green-ignored-lock green-history green-selection replace write-fails write-late worktree sha256 git-read-fails status-results status-stale status-first-parent status-unreadable status-variants status-late block-machine block-npx block-pnpm brief-machine brief-npx brief-pnpm upgrade159; do echo "v1-160.$c"; done
}
item160_case() {
 EXPECT="item 160: ${CASE#v1-160.}"
 v1_start
 must_accept 'phase result and handoff contract' cmd "$PY" - "${CASE#v1-160.}" "$(command -v shipcraft)" "$CW" "$CB" "$ACEITE" <<'PY160'
import ast,copy,datetime,json,os,re,resource,shlex,shutil,signal,subprocess,sys,time
from pathlib import Path
case,binary,cw,cb,acceptance=sys.argv[1:]
binary=str(Path(binary).resolve());cw,cb,acceptance=map(Path,(cw,cb,acceptance));realgit=shutil.which('git')
def load(number,names,namespace):
 source=(acceptance/f'lib/item{number}.sh').read_text().split(f"<<'PY{number}'\n",1)[1].split(f'\nPY{number}',1)[0]
 for node in ast.parse(source).body:
  if isinstance(node,ast.FunctionDef) and node.name in names:exec(compile(ast.Module(body=[node],type_ignores=[]),'fixture'+str(number),'exec'),namespace)
  elif isinstance(node,ast.Assign) and all(isinstance(t,ast.Name) and t.id in names for t in node.targets):exec(compile(ast.Module(body=[node],type_ignores=[]),'fixture'+str(number),'exec'),namespace)
 return namespace
load(146,{'put','run','ok','git','commit','install','fresh','init','pnpm','proxy','rows'},globals())
root,tools,call,base=fresh('phase160')
init(binary);installed=commit('install160');git('checkout','-qb','task160')
BLOCK_END=b"- Each phase ends by running `shipcraft phase <red|green> --result <ok|wrong-test|blocked> --handoff <file>` (the handoff: `Done:`, `Locked:`, `Next needs:`, at most 20 lines; `--reason <why>` with `wrong-test` and `blocked`, `--test <case id>` with `wrong-test`), and the session the user talks to reads the result from `shipcraft status` and the handoff from the file that command names, and gives the handoff to the next phase's prompt, except to a repair's RED, which gets only the tests, the reason and the interface. A phase that handed its steps to the user ends there, without a result: its commit and `shipcraft status` say how it ended. A phase that ends with no result and no commit is a failed attempt: set its leftover work aside as in the repair above before starting it again.\n"
RED_END=b'- End the phase with `shipcraft phase red --result <ok|blocked> --handoff <file>` (the handoff: `Done:`, `Locked:`, `Next needs:`, at most 20 lines; `--reason <why>` with `blocked`).\n'
GREEN_END=b'- End the phase with `shipcraft phase green --result <ok|wrong-test|blocked> --handoff <file>` (the handoff: `Done:`, `Locked:`, `Next needs:`, at most 20 lines; `--reason <why>` with `blocked`); report a wrong test with `--result wrong-test --test <id> --reason <why>`.\n'
HANDOFF=b'Done:\nTests written.\nLocked:\nThe interface.\nNext needs:\nImplement.\n'
handoff=root/'handoff160.txt';put(handoff,HANDOFF)
folder=Path(git('rev-parse','--git-path','shipcraft/phase')).resolve()
log=Path(git('rev-parse','--git-common-dir')).resolve()/'shipcraft/runs.jsonl'
def logbytes():return log.read_bytes() if log.exists() else None
def resultpath(phase):return folder/(phase+'.json')
def phase(phase='red',result='blocked',*args,**kw):
 return run(binary,'phase',phase,'--result',result,'--handoff',str(handoff),*args,**kw)
def opened():
 put('tests/new.case','1\n');ok(binary,'red','--all');commit('RED160')
 lock=next(Path('.shipcraft/locks').glob('*.json'));return lock,json.loads(lock.read_text())
def closed():
 lock,d=opened();put('value','1\n');commit('GREEN160');assert json.loads(lock.read_text())['state']=='closed'
 return lock,d
# Assertions take caller-owned expected values; helpers do not select verdicts.
def recorded(p,ph,res,lock='',tests=(),reason='',interface='',text=HANDOFF):
 assert p.returncode==0,(p.returncode,p.stdout,p.stderr)
 path=resultpath(ph);assert p.stdout+p.stderr==(f'shipcraft: phase {ph} ended {res}, recorded in {path}\n').encode(),(p.stdout,p.stderr)
 raw=path.read_bytes();assert raw.endswith(b'\n') and not raw.endswith(b'\n\n'),raw
 d=json.loads(raw);assert list(d)==['format','phase','result','head','lock','tests','reason','interface','handoff','at'],d
 assert {k:v for k,v in d.items() if k!='at'}==dict(format=1,phase=ph,result=res.replace('-','_'),head=git('rev-parse','HEAD'),lock=lock,tests=list(tests),reason=reason,interface=interface,handoff=text.decode()),d
 assert re.fullmatch(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d',d['at']),d
 assert abs(datetime.datetime.fromisoformat(d['at']).timestamp()-time.time())<60,d
 assert datetime.datetime.fromisoformat(d['at']).utcoffset()==datetime.datetime.now().astimezone().utcoffset(),d
 assert set(p.name for p in folder.iterdir())<= {'red.json','green.json'},list(folder.iterdir())
 return d
WHY_HANDOFF='Why: the next phase starts from this text, so it has the three headings Done:, Locked: and Next needs:, each with a line under it, in at most 20 lines'
WHY_FACT='Why: ok is the one result checked against git: a RED ends with its lock committed and open, a GREEN with that lock closed'
NEXT_FACT="Next: commit the phase's work, or end the phase with --result blocked --reason <why>"
def refused(p,first,why,nxt):
 assert p.returncode==1,(p.returncode,p.stdout,p.stderr)
 assert (p.stdout+p.stderr).decode()==first+'\n'+why+'\n'+nxt+'\n',(p.stdout,p.stderr)
def badhandoff(data,problem):
 put(handoff,data);before=logbytes();p=phase('green','ok')
 refused(p,'shipcraft refused: the handoff '+problem,WHY_HANDOFF,'Next: fix the handoff and run shipcraft phase again')
 assert logbytes()==before and not folder.exists()
def fact(ph,expected):
 before=logbytes();p=phase(ph,'ok');refused(p,f'shipcraft refused: phase {ph} cannot end ok: '+expected,WHY_FACT,NEXT_FACT)
 assert logbytes()==before and not folder.exists()
def seed(ph='red',**changes):
 d=dict(format=1,phase=ph,result='blocked',head=git('rev-parse','HEAD'),lock='',tests=[],reason='seed160',interface='',handoff=HANDOFF.decode(),at='2026-12-05T17:29:22-03:00');d.update(changes)
 put(resultpath(ph),json.dumps(d)+'\n');return d
def status():
 before=logbytes();p=run(binary,'status');assert logbytes()==before
 return p,[x for x in p.stdout.decode().splitlines() if x.startswith('shipcraft: phase ')]

if case=='control-fixture':
 lock,d=opened();assert d['format']==5 and d['state']=='open' and 'tests/new.case::value' in d['cases'],d
 assert any(x['layer']=='red' and x['result']=='passed' for x in rows())
 assert rows()[-1]['layer']=='hook' and Path('value').read_bytes()==b'0\n'
 assert not folder.exists();proxy("Path("+repr(str(cw/'proxy-control160'))+").touch()");assert ok('git','rev-parse','HEAD').strip() and (cw/'proxy-control160').exists()
 put('value','1\n');commit('GREEN control160')
 assert json.loads(lock.read_text())['state']=='closed' and rows()[-1]['layer']=='close'
elif case=='control-status':
 p,lines=status();assert p.returncode==0 and lines==[]
 assert p.stdout==b'shipcraft: branch task160\nshipcraft: layers: ci local (on this machine); review off\nshipcraft: roles: red not set (the session that starts the RED and GREEN chooses); green not set (the session that starts the RED and GREEN chooses); review off\nshipcraft: shipcraft hooks installed (commit-msg and post-commit)\nshipcraft: AGENTS.md block: current\nshipcraft: open locks: none\nshipcraft: this repository has no branch protection (GitHub free plan): `shipcraft merge` is the gate\n' and p.stderr==b'',(p.stdout,p.stderr)
 q,_=status();assert (q.returncode,q.stdout,q.stderr)==(p.returncode,p.stdout,p.stderr)
 assert not folder.exists() and not (cw/'pnpm-ran').exists()
 d=seed(reason='unique fixture control160');assert json.loads(resultpath('red').read_text())==d and d['reason']=='unique fixture control160'
 shutil.rmtree(folder);q,lines=status();assert lines==[] and (q.returncode,q.stdout,q.stderr)==(p.returncode,p.stdout,p.stderr)
elif case=='control-repair':
 # New init's repair rules must remain exactly the current 159 bytes.
 f85=load(85,{'OLD84','ROOT_LINE','CLEANUP','NEW','variant'},{});f142=load(142,{'NEW_LINE','PIN'},{'f85':f85});f145=load(145,{'BLOCK_LINE','CURRENT'},{'f142':f142})
 f150=load(150,{'MACHINE','NEXT_MACHINE','ROOT_LINE','pnpm_form'},{'f145':f145})
 old=f150['NEXT_MACHINE'];actual=Path('AGENTS.md').read_bytes()
 for line in old.splitlines():
  if line.startswith((b'- The GREEN session starts',b'- If the repair renames')):assert actual.splitlines().count(line)==1,line
 assert b'`shipcraft red --redo`' in actual and b'`shipcraft red --replace' in actual
elif case=='red-ok':
 lock,d=opened();put('unrelated160','dirty');before=logbytes()
 p=phase('red','ok');recorded(p,'red','ok',lock.stem);assert logbytes()==before
 assert Path('unrelated160').read_text()=='dirty' and git('status','--porcelain','--',str(lock))==''
elif case=='green-ok':
 lock,d=closed();put('value','dirty product allowed\n');before=logbytes()
 p=phase('green','ok');recorded(p,'green','ok',lock.stem);assert logbytes()==before
 assert Path('value').read_text()=='dirty product allowed\n'
elif case=='blocked-red':
 before=logbytes();reason=' \tneeds owner é \t';p=phase('red','blocked','--reason',reason)
 recorded(p,'red','blocked',reason=reason);assert logbytes()==before
 lock,d=opened();before=logbytes();recorded(phase('red','blocked','--reason','wait'),'red','blocked',lock.stem,reason='wait');assert logbytes()==before
elif case=='blocked-green':
 lock,d=opened();before=logbytes();recorded(phase('green','blocked','--reason','waiting'),'green','blocked',lock.stem,reason='waiting');assert logbytes()==before
 # Multiple open locks do not invent an association for blocked.
 put(lock.with_name('another160.json'),lock.read_bytes());git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','two open reader fixture');git('update-ref','HEAD',oid)
 before=logbytes();recorded(phase('green','blocked','--reason','many'),'green','blocked',reason='many');assert logbytes()==before
elif case=='wrong-test':
 lock,d=opened();ids=d['cases'];reason=' \t'+'é'*148+' \t';assert len(reason.encode())==300
 before=logbytes();p=run(binary,'phase','green','--interface',reason,'--test',ids[-1],'--handoff',str(handoff),'--reason',reason,'--test',ids[0],'--result','wrong-test','--test',ids[-1])
 recorded(p,'green','wrong-test',lock.stem,[ids[-1],ids[0],ids[-1]],reason,reason);assert logbytes()==before
elif case=='unknown-test':
 lock,d=opened();known=d['cases'][0]
 before=logbytes();p=phase('green','wrong-test','--reason','incorrect','--test',known,'--test',known+'suffix','--test','later160')
 refused(p,f'shipcraft refused: {known}suffix is not a case of an open lock at HEAD','Why: a wrong test is reported by the id the lock holds, so the repair knows which locked case to fix','Next: name the case as the open lock lists it (shipcraft status names the lock), or end the phase with --result blocked --reason <why>')
 assert logbytes()==before and not folder.exists()
 git('reset','--hard',installed);put(handoff,HANDOFF);p=phase('green','wrong-test','--reason','none','--test',known)
 refused(p,f'shipcraft refused: {known} is not a case of an open lock at HEAD','Why: a wrong test is reported by the id the lock holds, so the repair knows which locked case to fix','Next: name the case as the open lock lists it (shipcraft status names the lock), or end the phase with --result blocked --reason <why>')
elif case=='arguments':
 usage=ok(binary,'--help');assert usage.endswith(b'     | shipcraft phase <red|green> --result <ok|wrong-test|blocked> [--reason <text>] [--test <case id>]... [--interface <text>] --handoff <file|->\n')
 invalid=[[],['blue'],['red','--result','ok'],['red','--result','no','--handoff','missing'],['red','--result','blocked','--handoff','missing'],['red','--result','wrong-test','--reason','why','--test','id','--handoff','missing'],['green','--result','wrong-test','--reason','why','--handoff','missing']]
 good=['red','--result','ok','--handoff','missing']
 invalid += [['green','--result','wrong-test','--test','id','--handoff','missing'],['green','--result','blocked','--reason','why','--interface','proposal','--handoff','missing'],['red','--result','blocked','--reason','why','--test','id','--handoff','missing']]
 invalid += [good+tail for tail in (['--reason','why'],['--test','id'],['--interface','new'],['--result','ok'],['--handoff','-'],['--unknown'],['tail'],['--reason'])]
 for args in invalid:
  before=logbytes();p=run(binary,'phase',*args,input=b'not a handoff')
  assert p.returncode==2 and p.stdout==b'' and b'invalid arguments' in p.stderr and usage in p.stderr,(args,p.stdout,p.stderr)
  assert logbytes()==before and not folder.exists()
elif case=='text-arguments':
 for option in ('--reason','--interface'):
  for value in ('',' \t','a\nb','a\rb','é'*150+'x'):
   args=['green','--result','wrong-test','--test','id','--handoff','missing','--reason','why']
   if option=='--reason':args=args[:-2]
   args += [option,value];before=logbytes();p=run(binary,'phase',*args)
   assert p.returncode==2 and b'invalid arguments' in p.stderr and b'--handoff <file|->' in p.stderr,(option,value,p.stdout,p.stderr)
   assert logbytes()==before and not folder.exists()
 for opt in ('--reason','--interface'):
  p=phase('green','wrong-test','--reason','why','--test','id',opt,'again') if opt=='--reason' else phase('green','wrong-test','--reason','why','--test','id',opt,'one',opt,'two')
  assert p.returncode==2 and b'invalid arguments' in p.stderr
elif case=='unborn':
 empty=cw/'unborn160';empty.mkdir();git('init','-q','-b','main',empty)
 ok(binary,'init','--lang','other','--command','true {junit}','--glob','tests/*',cwd=empty)
 p=phase('red','blocked','--reason','wait',cwd=empty)
 assert p.returncode==2 and p.stdout==b'' and p.stderr==b'shipcraft: error: phase needs a commit at HEAD\n',(p.stdout,p.stderr)
 assert not (empty/'.git/shipcraft/phase').exists()
elif case=='handoff-read':
 handoff.unlink();before=logbytes();p=phase('red','ok')
 assert p.returncode==1 and (p.stdout+p.stderr).decode().splitlines()[0].startswith('shipcraft refused: the handoff could not be read ('),(p.stdout,p.stderr)
 lines=(p.stdout+p.stderr).decode().splitlines();assert lines[1:]==[WHY_HANDOFF,'Next: fix the handoff and run shipcraft phase again']
 assert not folder.exists() and logbytes()==before
 handoff.mkdir();p=phase('red','ok');assert p.returncode==1 and b'the handoff could not be read (' in p.stdout+p.stderr and not folder.exists()
elif case=='handoff-encoding':
 badhandoff(b'\xff\r', 'is not UTF-8');badhandoff(HANDOFF+b'\r','has a carriage return')
elif case=='handoff-empty-limit':
 badhandoff(b'','is empty');badhandoff(HANDOFF+b'\n'*15,'has 21 lines, more than 20')
 text=HANDOFF+b'\n'*14;put(handoff,text);before=logbytes();recorded(phase('red','blocked','--reason','20'),'red','blocked',reason='20',text=text);assert logbytes()==before
elif case=='handoff-shape':
 for data,problem in [(b'outside\n'+HANDOFF,'line 1 comes before Done:'),(b'Done:\na\nDone:\nb\n','line 3 repeats Done:'),(b'Locked:\na\n','line 1 has Locked: out of order'),(b'Done:\n \t\nLocked:\nx\nNext needs:\nx\n','Done: has no line under it'),(b'Done:\nx\nLocked:\nx\n','Next needs: is missing'),(b'Done:\nx\nLocked:\nx\nNext needs:\n','Next needs: has no line under it')]:badhandoff(data,problem)
elif case=='handoff-normalize':
 text=b'\nDone:\n\xe2\x80\xa8\xe2\x80\xa9\nLocked:\nquoted "\\\t\nNext needs:\nready\n'
 before=logbytes();p=run(binary,'phase','green','--reason','stdin','--handoff','-','--result','blocked',input=b'\xef\xbb\xbf'+text.rstrip(b'\n').replace(b'\n',b'\r\n'))
 assert p.returncode==0,(p.stdout,p.stderr)
 recorded(p,'green','blocked',reason='stdin',text=text);assert logbytes()==before
 nested=root/'nested160';nested.mkdir();put(nested/'relative.txt',HANDOFF.rstrip(b'\n'))
 p=run(binary,'phase','red','--result','blocked','--reason','relative','--handoff','relative.txt',cwd=nested)
 recorded(p,'red','blocked',reason='relative')
elif case=='red-facts':
 fact('red','HEAD holds no open lock');lock,d=opened();head=git('rev-parse','HEAD');path=next(iter(d['files']))
 original=Path(path).read_bytes();put(path,original+b'\n');fact('red',path+' differs from HEAD')
 git('add',path);put(path,original);fact('red',path+' differs from HEAD');git('reset','--hard',head)
 put(lock.with_name('z160.json'),b'{broken\n');git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','malformed counts as open');git('update-ref','HEAD',oid)
 fact('red','HEAD holds 2 open locks')
elif case=='green-facts':
 lock,d=opened();fact('green','HEAD still holds an open lock, '+str(lock))
 put('value','1\n');commit('GREEN facts160');head=git('rev-parse','HEAD');raw=lock.read_bytes()
 put(lock,raw+b' ');fact('green',str(lock)+' is not committed');git('add',str(lock));put(lock,raw);fact('green',str(lock)+' is not committed');git('reset','--hard',head)
 put(lock.parent/'z160.json',raw);put(lock.parent/'a160.json',raw);fact('green','.shipcraft/locks/a160.json is not committed')
elif case=='green-ignored-lock':
 closed_lock,d=closed();known=set(closed_lock.parent.glob('*.json'))
 exclude=Path(git('rev-parse','--git-path','info/exclude'));original=exclude.read_bytes()
 put(exclude,original+b'\n*.json\n');put('tests/second.case','2\n');ok(binary,'red','--all')
 pending=set(closed_lock.parent.glob('*.json'))-known;assert len(pending)==1,pending
 lock=pending.pop();raw=lock.read_bytes();assert json.loads(raw)['state']=='open'
 assert git('check-ignore','--',str(lock))==str(lock)
 # Control: the identical uncommitted RED is already refused without the ignore rule.
 put(exclude,original);fact('green',str(lock)+' is not committed')
 put(exclude,original+b'\n*.json\n');assert lock.read_bytes()==raw
 assert git('check-ignore','--',str(lock))==str(lock)
 before=logbytes();p=phase('green','ok')
 assert p.returncode==1,(p.returncode,p.stdout,p.stderr,'result written',resultpath('green').exists())
 refused(p,'shipcraft refused: phase green cannot end ok: '+str(lock)+' is not committed',WHY_FACT,NEXT_FACT)
 assert not resultpath('green').exists() and not folder.exists() and logbytes()==before
elif case=='green-history':
 fact('green','no lock was closed since main')
 git('branch','-D','main');fact('green','no lock was closed since the first commit');git('branch','main',installed)
 lock,d=closed();git('branch','-f','main','HEAD');fact('green','no lock was closed since main')
 git('branch','-D','main');before=logbytes();recorded(phase('green','ok'),'green','ok',lock.stem);assert logbytes()==before
elif case=='green-selection':
 lock,d=closed();closed_bytes=lock.read_bytes();lock.unlink()
 for name in ('a160.json','z160.json'):put(lock.parent/name,json.dumps(d))
 git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','parallel open readers');git('update-ref','HEAD',oid)
 for name in ('z160.json','a160.json'):put(lock.parent/name,closed_bytes)
 git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','simultaneous close readers');git('update-ref','HEAD',oid)
 before=logbytes();recorded(phase('green','ok'),'green','ok','a160');assert logbytes()==before
 put(lock.parent/'b160.json',json.dumps(d));git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','next open');git('update-ref','HEAD',oid)
 put(lock.parent/'b160.json',closed_bytes);git('add','-A');tree=git('write-tree');oid=git('commit-tree',tree,'-p',git('rev-parse','HEAD'),'-m','nearest close');git('update-ref','HEAD',oid)
 before=logbytes();recorded(phase('green','ok'),'green','ok','b160');assert logbytes()==before
elif case=='replace':
 lock,d=opened();seed('red',reason='old');put(folder/'green.json',b'other phase sentinel\n');before=logbytes()
 recorded(phase('red','blocked','--reason','new'),'red','blocked',lock.stem,reason='new')
 assert (folder/'green.json').read_bytes()==b'other phase sentinel\n' and logbytes()==before
elif case=='write-fails':
 folder.mkdir(parents=True);target=resultpath('red');target.mkdir();put(target/'sentinel','kept');before=logbytes();p=phase('red','blocked','--reason','write')
 first=(p.stdout+p.stderr).decode().splitlines()[0]
 assert p.returncode==1 and first.startswith(f'shipcraft refused: the phase result could not be written to {target} (') and first.endswith(')'),(p.stdout,p.stderr)
 refused(p,first,'Why: the result is the one fact the session that starts the phases reads, so a phase never ends on a result that was not recorded; an earlier result is left as it was',f'Next: make {target} writable and run shipcraft phase again')
 assert logbytes()==before and (target/'sentinel').read_text()=='kept' and list(folder.iterdir())==[target]
 shutil.rmtree(target);put(root/'target160','old');target.symlink_to(root/'target160');p=phase('red','blocked','--reason','link');assert p.returncode==1 and b'shipcraft refused: the phase result could not be written to ' in p.stdout+p.stderr
 assert target.is_symlink() and (root/'target160').read_text()=='old' and list(folder.iterdir())==[target]
elif case=='write-late':
 seed();target=resultpath('red');old=target.read_bytes();before=logbytes()
 def limited():
  signal.signal(signal.SIGXFSZ,signal.SIG_IGN);resource.setrlimit(resource.RLIMIT_FSIZE,(128,128))
 p=phase('red','blocked','--reason','late write',preexec_fn=limited)
 first=(p.stdout+p.stderr).decode().splitlines()[0];assert first.startswith(f'shipcraft refused: the phase result could not be written to {target} ('),(p.stdout,p.stderr)
 refused(p,first,'Why: the result is the one fact the session that starts the phases reads, so a phase never ends on a result that was not recorded; an earlier result is left as it was',f'Next: make {target} writable and run shipcraft phase again')
 assert target.read_bytes()==old and list(folder.iterdir())==[target] and logbytes()==before
elif case=='worktree':
 wt=cw/'linked160';git('worktree','add','-qb','linked160',wt);put(wt/'handoff.txt',HANDOFF);before=logbytes()
 p=run(binary,'phase','green','--result','blocked','--reason','linked','--handoff','handoff.txt',cwd=wt)
 own=Path(ok(realgit,'-C',wt,'rev-parse','--git-path','shipcraft/phase').decode().strip()).resolve()/'green.json'
 assert p.returncode==0 and p.stdout+p.stderr==f'shipcraft: phase green ended blocked, recorded in {own}\n'.encode(),(p.stdout,p.stderr)
 assert json.loads(own.read_text())['handoff']==HANDOFF.decode() and not folder.exists() and logbytes()==before
 q=run(binary,'status',cwd=wt);assert f'shipcraft: phase green: blocked at {git("rev-parse","HEAD")[:12]}\n'.encode() in q.stdout
 p,lines=status();assert p.returncode==0 and lines==[]
elif case=='sha256':
 other=cw/'sha256160';other.mkdir();p=run(realgit,'init','-q','--object-format=sha256','-b','main',other);assert p.returncode==0,(p.stdout,p.stderr)
 os.chdir(other);git('config','user.name','fixture160');git('config','user.email','fixture@example.invalid');put('one','one');ok(binary,'init','--lang','other','--command','true {junit}','--glob','tests/*');commit('SHA256');put('handoff',HANDOFF)
 head=git('rev-parse','HEAD');assert len(head)==64
 p=run(binary,'phase','red','--result','blocked','--reason','sha256','--handoff','handoff')
 assert p.returncode==0 and json.loads(Path('.git/shipcraft/phase/red.json').read_text())['head']==head,(p.stdout,p.stderr)
elif case=='git-read-fails':
 lock,d=closed();proxy("if 'log' in a or 'rev-list' in a or 'diff-tree' in a:\n Path("+repr(str(cw/'git-fault160'))+").touch();raise SystemExit(93)")
 p=phase('green','ok');assert p.returncode==1,(p.stdout,p.stderr)
 assert (cw/'git-fault160').exists(),(p.stdout,p.stderr)
 refused(p,'shipcraft refused: phase green cannot end ok: no lock was closed since main',WHY_FACT,NEXT_FACT)
 assert not folder.exists()
 ancestor=git('rev-parse','HEAD^');seed(head=ancestor);p,lines=status();assert p.returncode==0 and lines==[f'shipcraft: phase red: blocked at {ancestor[:12]} (stale: HEAD moved)']
elif case=='status-results':
 head=git('rev-parse','HEAD')
 for res,display in [('ok','ok'),('wrong_test','wrong-test'),('blocked','blocked')]:
  seed('red',result='blocked');seed('green',result=res);p,lines=status()
  assert p.returncode==0 and lines==[f'shipcraft: phase red: blocked at {head[:12]}',f'shipcraft: phase green: {display} at {head[:12]}'],p.stdout
  all_lines=p.stdout.decode().splitlines();i=next(i for i,l in enumerate(all_lines) if l.startswith('shipcraft: open locks:'));assert all_lines[i+1:i+3]==lines
elif case=='status-stale':
 put('history160','after base');commit('phase history160')
 head=git('rev-parse','HEAD');seed(head=base);p,lines=status();assert lines==[f'shipcraft: phase red: blocked at {base[:12]} (stale: HEAD moved)']
 seed(head=head);put('unrelated','advance');commit('advance160');p,lines=status();assert lines==[f'shipcraft: phase red: blocked at {head[:12]}']
 git('branch','-f','main','HEAD');p,lines=status();assert lines==[f'shipcraft: phase red: blocked at {head[:12]} (stale: HEAD moved)']
elif case=='status-first-parent':
 put('history160','after base');commit('first parent160')
 first=git('rev-parse','HEAD');tree=git('rev-parse','HEAD^{tree}');side=git('commit-tree',tree,'-p',first,'-m','side160');merge=git('commit-tree',tree,'-p',first,'-p',side,'-m','merge160');git('update-ref','HEAD',merge)
 seed(head=side);p,lines=status();assert p.returncode==0 and lines==[f'shipcraft: phase red: blocked at {side[:12]} (stale: HEAD moved)']
 seed(head=first);p,lines=status();assert lines==[f'shipcraft: phase red: blocked at {first[:12]}']
elif case=='status-unreadable':
 d=seed();target=resultpath('red')
 variants=[b'not JSON',b'{}',b'[]',b'\xff',json.dumps(dict(d,format=2)).encode(),json.dumps(dict(d,phase='green')).encode(),json.dumps(dict(d,head='ab')).encode(),json.dumps(dict(d,tests=[1])).encode(),json.dumps(dict(d,result='wrong-test')).encode(),json.dumps(dict(d,reason=None)).encode()]
 for data in variants:
  put(target,data);p,lines=status();assert p.returncode==0 and lines==['shipcraft: phase red: result file unreadable'],(data,p.stdout,p.stderr)
 target.unlink();target.mkdir();p,lines=status();assert p.returncode==0 and lines==['shipcraft: phase red: result file unreadable']
elif case=='status-variants':
 d=seed();d['extra']='allowed';put(resultpath('red'),json.dumps(dict(reversed(list(d.items())))))
 p,lines=status();assert p.returncode==0 and lines==[f'shipcraft: phase red: blocked at {d["head"][:12]}']
 resultpath('red').chmod(0)
 try:p,lines=status()
 finally:resultpath('red').chmod(0o644)
 assert p.returncode==0 and lines==['shipcraft: phase red: result file unreadable']
elif case=='status-late':
 d=seed()
 # Existing real gh stub can fail at the final protection lookup without changing status's success.
 (tools/'gh').unlink();put(tools/'gh','#!'+sys.executable+'\nimport sys\nprint("phase160 unavailable",file=sys.stderr)\nraise SystemExit(1)\n',0o755)
 p,lines=status();assert p.returncode==0 and lines==[f'shipcraft: phase red: blocked at {d["head"][:12]}'],(p.stdout,p.stderr)
 assert b'phase160 unavailable' in p.stdout
 assert p.stdout.decode().splitlines().index(lines[0])>p.stdout.decode().splitlines().index('shipcraft: open locks: none')
elif case in ('block-machine','block-npx','block-pnpm','brief-machine','brief-npx','brief-pnpm','upgrade159'):
 f85=load(85,{'OLD84','ROOT_LINE','CLEANUP','NEW','variant'},{});f142=load(142,{'NEW_LINE','PIN'},{'f85':f85});f145=load(145,{'BLOCK_LINE','CURRENT'},{'f142':f142})
 f150=load(150,{'MACHINE','NEXT_MACHINE','ROOT_LINE','pnpm_form'},{'f145':f145})
 root,tools,call,base=fresh('onboarding160')
 if case=='block-machine':
  init(binary);actual=Path('AGENTS.md').read_bytes();assert actual==f150['NEXT_MACHINE']
  lines=actual.splitlines(keepends=True);i=next(i for i,l in enumerate(lines) if l.startswith(b'- A session told'));assert lines[i+1]==BLOCK_END
 elif case=='block-npx':
  init(call);assert Path('AGENTS.md').read_bytes()==f85['variant'](f150['NEXT_MACHINE'],True)
 elif case=='block-pnpm':
  put('pnpm-lock.yaml','lockfileVersion: 9.0\n');pnpm();init(call)
  assert Path('AGENTS.md').read_bytes()==f150['pnpm_form'](f150['NEXT_MACHINE']) and not (cw/'pnpm-ran').exists()
 elif case=='brief-machine':
  init(binary)
  for ph,line in [('red',RED_END),('green',GREEN_END)]:
   data=Path('.shipcraft/briefs',ph+'.md').read_bytes();assert data.splitlines(keepends=True)[-3]==line and data.count(line)==1,data
 elif case=='brief-npx':
  init(call)
  for ph,line in [('red',RED_END),('green',GREEN_END)]:
   line=line.replace(b'`shipcraft ',b'`npx -- shipcraft ');data=Path('.shipcraft/briefs',ph+'.md').read_bytes();assert data.splitlines(keepends=True)[-3]==line and data.count(line)==1,data
 elif case=='brief-pnpm':
  put('pnpm-lock.yaml','lockfileVersion: 9.0\n');pnpm();init(call)
  for ph,line in [('red',RED_END),('green',GREEN_END)]:
   line=line.replace(b'`shipcraft ',b'`pnpm exec shipcraft ');data=Path('.shipcraft/briefs',ph+'.md').read_bytes();assert data.splitlines(keepends=True)[-3]==line and data.count(line)==1,data
 elif case=='upgrade159':
  old=f150['NEXT_MACHINE'].replace(BLOCK_END,b'');assert BLOCK_END not in old
  put('AGENTS.md',b'owner160\n'+old+b'tail160',0o751);out=init(binary)
  assert Path('AGENTS.md').read_bytes()==b'owner160\n'+f150['NEXT_MACHINE']+b'tail160' and b'shipcraft: replaced the shipcraft block in AGENTS.md' in out
else:raise AssertionError('unrouted item160 case: '+case)

PY160
 pass
}
