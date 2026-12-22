# Item 165, spec 9599721: public CLI and real Git; custom JUnit runner.
item165_langs() { echo core; }
item165_cases() {
 local c
 for c in hook-shipcraft hook-command hook-unmapped hook-two hook-copy red-narrowed red-all red-fallback red-redo red-replace ci-clean ci-copy checks build build-fails control control-fallback docs; do echo "v1-165.$c"; done
}
item165_case() {
 EXPECT="item 165: ${CASE#v1-165.}"; v1_start
 must_accept 'suite step contract' cmd "$PY" - "${CASE#v1-165.}" "$(command -v shipcraft)" "$CW" "$ACEITE/.." <<'PY165'
import json,os,shlex,subprocess,sys,tomllib
from pathlib import Path
case,binary,cw,source=sys.argv[1:]
binary=str(Path(binary).resolve());cw=Path(cw).resolve();source=Path(source).resolve()
env=dict(os.environ,SHIPCRAFT_STEP='stale')
# Git's inherited hook variables belong to the battery, never to this fixture.
for k in subprocess.check_output(['git','rev-parse','--local-env-vars'],text=True).splitlines()+['GIT_CEILING_DIRECTORIES']:env.pop(k,None)
root=cw/'project165';root.mkdir()
def run(*args):
 p=subprocess.run(list(map(str,args)),cwd=root,env=env,capture_output=True,timeout=60)
 print('$',shlex.join(map(str,args)),'exit',p.returncode,repr(p.stdout),repr(p.stderr),flush=True)
 return p
def ok(*args):
 p=run(*args);assert p.returncode==0,(args,p.returncode,p.stdout,p.stderr);return p.stdout
def git(*args):return ok('git',*args).decode().strip()
def put(path,text):
 p=root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text);return p
def commit(message):
 git('add','-A');git('commit','-qm',message)
def rows(kind):
 p=cw/(kind+'.log');return [s.split('|') for s in p.read_text().splitlines()] if p.exists() else []
def clear():
 for p in cw.glob('*.log'):p.unlink()
def locks():return [json.loads(p.read_text()) for p in sorted((root/'.shipcraft/locks').glob('*.json'))]
def events():return [json.loads(s) for s in (root/'.git/shipcraft/runs.jsonl').read_text().splitlines()]
def fixture(filter='command',two=False,mapped=True,build=True):
 git('init','-q','-b','main');git('config','user.name','Acceptance165');git('config','user.email','acceptance165@example.invalid')
 put('value','0\n');put('tests/base.case','0\n')
 # All observers live outside the repository, including on index/HEAD copies.
 put('observe.sh','printf "%s|%s|%s|%s\\n" "${SHIPCRAFT_STEP-unset}" "${SHIPCRAFT_FILES+set}" "${SHIPCRAFT_CASES+set}" "$PWD" >> '+shlex.quote(str(cw))+'/"$1".log\n')
 put('suite.sh','sh observe.sh "$1"\nexec '+shlex.quote(sys.executable)+' runner.py "$2"\n')
 put('check.sh','sh observe.sh check\n')
 put('build.sh','sh observe.sh build\n[ ! -f '+shlex.quote(str(cw/'fail-build'))+' ]\n')
 put('runner.py', '''import os,sys
from pathlib import Path
import xml.etree.ElementTree as E
suite=E.Element('testsuite')
files=sorted(Path('tests').glob('*.case'))
selected=os.environ.get('SHIPCRAFT_FILES')
if selected and not os.environ.get('SHIPCRAFT_CASES'):
 chosen=Path(selected).read_bytes().split(b'\\0');files=[p for p in files if os.fsencode(p.resolve()) in chosen]
for p in files:
 attrs={'name':p.stem}
 if MAPPED:attrs.update(file=str(p),classname=str(p))
 else:attrs['name']='opaque165_'+p.stem
 node=E.SubElement(suite,'testcase',attrs)
 if p.name!='base.case' and int(p.read_text())!=int(Path('value').read_text()):E.SubElement(node,'failure',message='value165')
E.ElementTree(suite).write(sys.argv[1],encoding='utf-8',xml_declaration=True)
'''.replace('MAPPED',repr(mapped)))
 ok(binary,'init','--lang','other','--command','sh suite.sh suite {junit}','--glob','tests/**')
 # Init supplies real hooks/briefs. Top-level and explicit suites are both covered.
 cfg='shipcraft_min = "0.0"\n'
 if not two:
  cfg+='test_command = "sh suite.sh suite {junit}"\ntest_globs = ["tests/**"]\nfilter = '+json.dumps(filter)+'\ncheck = "sh check.sh"\n'
 if build:cfg+='\n[build]\ncommand = "sh build.sh"\n'
 if two:
  for name,f in [('alpha','shipcraft'),('beta','command')]:
   cfg+='\n[[suite]]\nname = '+json.dumps(name)+'\nroot = "."\ncommand = '+json.dumps('sh suite.sh '+name+' {junit}')+'\nglobs = ["tests/**"]\nfilter = '+json.dumps(f)+'\ncheck = "sh check.sh"\n'
 put('.shipcraft.toml',cfg);commit('fixture165 baseline');git('checkout','-qb','feature165');clear()
def red(*args):return ok(binary,'red',*args)
def opened():
 put('tests/new.case','1\n');red('--base','main');commit('fixture165 RED');clear()
def green():
 put('value','1\n');commit('fixture165 GREEN');clear()

if case=='hook-shipcraft':
 fixture(filter='shipcraft');opened();put('value','1\n');commit('fixture165 close')
 assert [r[:3] for r in rows('suite')]==[['hook','set','set']],rows('suite')
 assert locks()[0]['state']=='closed' and not rows('check') and not rows('build')
elif case=='hook-command':
 fixture();opened();put('value','1\n');git('add','value');ok(binary,'check')
 assert [r[:3] for r in rows('suite')]==[['hook','set','set']],rows('suite')
 assert locks()[0]['state']=='closed' and not rows('check') and not rows('build')
elif case=='hook-unmapped':
 fixture(mapped=False);put('tests/new.case','1\n');red('--all');commit('fixture165 unmapped RED');clear();put('value','1\n');commit('fixture165 close')
 assert [r[:3] for r in rows('suite')]==[['hook','','set']],rows('suite')
 assert locks()[0]['state']=='closed'
elif case=='hook-two':
 fixture(two=True);opened();put('value','1\n');commit('fixture165 close')
 assert [r[:3] for r in rows('alpha')]==[['hook','set','set']],rows('alpha')
 assert [r[:3] for r in rows('beta')]==[['hook','set','set']],rows('beta')
 assert locks()[0]['state']=='closed' and not rows('check') and not rows('build')
elif case=='hook-copy':
 fixture();opened();put('value','1\n');git('add','value');put('value','0\n')
 msg=put('message.md','fixture165 staged GREEN\n');ok(binary,'check','--commit-msg',msg)
 assert [r[:3] for r in rows('suite')]==[['hook','set','set']],rows('suite')
 assert Path(rows('suite')[0][3]).resolve()!=root and (root/'value').read_text()=='0\n'
 assert (root/'.git/shipcraft/close').is_file() and locks()[0]['state']=='open'
elif case=='red-narrowed':
 fixture();put('tests/new.case','1\n');red('--base','main')
 assert [r[:3] for r in rows('suite')]==[['red-narrowed','set',''],['red','set','set']],rows('suite')
 assert locks()[0]['failing_at_red']==['tests/new.case::new'] and events()[-1]['selection']=='changed'
elif case=='red-all':
 fixture();put('tests/new.case','1\n');red('--all')
 assert [r[:3] for r in rows('suite')]==[['red','',''],['red','set','set']],rows('suite')
 assert events()[-1]['fallback']=='--all' and locks()[0]['state']=='open'
elif case=='red-fallback':
 fixture();put('tests/helper.txt','support165\n');put('tests/base.case','0\n')
 # No selected file has a case; unchanged baseline failure is found only in full run.
 put('value','-1\n');put('tests/legacy.case','1\n');commit('fixture165 existing failure');git('branch','-f','main','HEAD');put('tests/helper.txt','changed support165\n');clear()
 red('--base','main')
 assert [r[:3] for r in rows('suite')]==[['red-narrowed','set',''],['red','',''],['red','set','set']],rows('suite')
 assert events()[-1]['fallback']=='file without cases' and locks()[0]['failing_at_red']==['tests/legacy.case::legacy']
elif case=='red-redo':
 fixture();opened();put('tests/new.case','2\n');red('--redo','--base','main')
 assert [r[:3] for r in rows('suite')]==[['red-narrowed','set',''],['red','set','set']],rows('suite')
 assert events()[-1]['redo'] is True and locks()[0]['failing_at_red']==['tests/new.case::new']
elif case=='red-replace':
 fixture();opened();(root/'tests/new.case').rename(root/'tests/renamed.case');red('--replace','--reason','rename fixture165','--all')
 assert [r[:3] for r in rows('suite')]==[['red','',''],['red','set','set']],rows('suite')
 assert sorted(d['state'] for d in locks())==['abandoned','open'] and events()[-1]['replace'] is True
elif case=='ci-clean':
 fixture();opened();green();ok(binary,'ci','--base','main')
 assert [r[:3] for r in rows('suite')]==[['ci','','']],rows('suite')
 assert Path(rows('suite')[0][3]).resolve()==root and events()[-1]['result']=='passed'
elif case=='ci-copy':
 fixture(build=False);opened();green();put('value','0\n');ok(binary,'ci','--base','main')
 assert [r[:3] for r in rows('suite')]==[['ci','','']],rows('suite')
 assert Path(rows('suite')[0][3]).resolve()!=root and (root/'value').read_text()=='0\n'
 assert events()[-1]['result']=='passed'
elif case=='checks':
 fixture(two=True);put('tests/new.case','1\n');red('--base','main');first=rows('check');commit('fixture165 RED');green();ok(binary,'ci','--base','main')
 assert [r[:3] for r in first]==[['unset','',''],['unset','','']],first
 assert [r[:3] for r in rows('check')]==[['unset','',''],['unset','','']],rows('check')
elif case=='build':
 fixture();put('tests/new.case','1\n');red('--all');first=rows('build');commit('fixture165 RED');green();ok(binary,'ci','--base','main')
 assert [r[:3] for r in first]==[['unset','','']],first
 assert [r[:3] for r in rows('build')]==[['unset','','']],rows('build')
elif case=='build-fails':
 fixture();(cw/'fail-build').touch();p=run(binary,'red','--all')
 assert p.returncode==1 and events()[-1]['code']=='build-failed' and not locks() and not rows('suite')
 assert [r[:3] for r in rows('build')]==[['unset','','']],rows('build')
elif case=='control':
 # Same observers and commands; ignores the new field, pins distinctive path evidence.
 for i,(f,two,mapped,build) in enumerate([('shipcraft',False,True,True),('command',True,True,True),('command',False,False,True),('command',False,True,False)]):
  root=cw/('control165-'+str(i));root.mkdir();fixture(f,two,mapped,build);put('tests/new.case','1\n');red('--all')
  d=locks()[0];assert d['state']=='open' and len(d['failing_at_red'])==(2 if two else 1),d
  assert any(('opaque165_new' if not mapped else 'new') in s for s in d['failing_at_red']),d
  commit('fixture165 RED');clear();put('value','1\n');git('add','value');put('value','0\n');ok(binary,'check')
  names=['alpha','beta'] if two else ['suite']
  for name in names:
   observed=rows(name);assert len(observed)==1 and observed[0][1:3]==(['','set'] if not mapped else ['set','set']) and Path(observed[0][3]).resolve()!=root,observed
  assert locks()[0]['state']=='closed' and not rows('check') and not rows('build')
  put('value','1\n');commit('fixture165 GREEN');clear();put('value','0\n') if not build else None
  ok(binary,'ci','--base','main')
  for name in names:assert len(rows(name))==1 and rows(name)[0][1:3]==['',''],rows(name)
  assert events()[-1]['result']=='passed' and len(rows('build'))==int(build)
elif case=='control-fallback':
 fixture();put('tests/legacy.case','1\n');put('tests/helper.txt','old\n');commit('fixture165 old failure');git('branch','-f','main','HEAD');put('tests/helper.txt','new\n');clear();red('--base','main')
 assert [r[1:3] for r in rows('suite')]==[['set',''],['',''],['set','set']],rows('suite')
 assert events()[-1]['fallback']=='file without cases' and locks()[0]['failing_at_red']==['tests/legacy.case::legacy']
 assert len(rows('check'))==1 and len(rows('build'))==1
elif case=='docs':
 text=(source/'docs/spec.md').read_text();section=text.split('### Any runner: the RED cases as files\n',1)[1].split('### `filter`',1)[0]
 paragraph="Every suite command `shipcraft` runs also gets `SHIPCRAFT_STEP`, a literal value naming the step that runs it: `hook` (`shipcraft check`, the hook's run), `red-narrowed` (`red`'s narrowed first run, item 55), `red` (every other suite run of `red`, item 53's second run included) or `ci` (`shipcraft ci`), whether or not a list variable is set. No other command `shipcraft` runs gets it, even when inherited. A command can narrow the hook alone with it (item 165)."
 assert paragraph in section and section.index('A variable is set only')<section.index(paragraph)
 assert '- [The suite command learns which step runs it (item 165)](spec/item-165.md)' in section
 version=tomllib.loads((source/'nucleo/Cargo.toml').read_text())['package']['version']
 assert 'This contract is **'+version+'**' in text.split('## 11. Versioning',1)[1],version
else:raise AssertionError('unrouted '+case)
PY165
 pass
}
