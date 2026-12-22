# Item 166: public CLI, real Git, canned cargo-nextest 0.9.152 JUnit.
item166_langs() { echo core; }
item166_cases() {
 local c
 for c in repro fixture-control root-package directory-main module-holder nested-path package-bytes suite-root declaration-boundaries unit-guard short-id slash-id manifest-missing manifest-invalid manifest-virtual manifest-test manifest-autotests manifest-toml ambiguous-modules duplicate-packages src-collision unreadable-module hook-files hook-control hook-broke hook-unmapped hook-copy filter-shipcraft support support-only left-out all unmapped-pass redo precedence-control red-log-fails red-write-fails hook-missing hook-log-fails docs; do echo "v1-166.$c"; done
}
item166_case() {
 EXPECT="item 166: ${CASE#v1-166.}"; v1_start
 must_accept 'nextest file mapping contract' cmd "$PY" - "${CASE#v1-166.}" "$(command -v shipcraft)" "$CW" "$ACEITE/.." <<'PY166'
import hashlib,json,os,shlex,subprocess,sys,tomllib
from pathlib import Path
case,binary,cw,source=sys.argv[1:]
binary=str(Path(binary).resolve());cw=Path(cw).resolve();source=Path(source).resolve()
env=dict(os.environ,SHIPCRAFT_STEP='stale')
for k in subprocess.check_output(['git','rev-parse','--local-env-vars'],text=True).splitlines()+['GIT_CEILING_DIRECTORIES']:env.pop(k,None)
root=cw/'project166';root.mkdir();record=cw/'observed166.jsonl'
def run(*args):
 p=subprocess.run(list(map(str,args)),cwd=root,env=env,capture_output=True,text=True,timeout=90)
 print('$',shlex.join(map(str,args)),'exit',p.returncode,'\n'+p.stdout+p.stderr,flush=True);return p
def ok(*args):
 p=run(*args);assert p.returncode==0,(args,p.returncode,p.stdout,p.stderr);return p
def git(*args):return ok('git',*args).stdout.strip()
def put(path,data):
 p=root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data if isinstance(data,bytes) else data.encode());return p
def commit(message):git('add','-A');return ok('git','commit','-qm',message)
def entries():return [json.loads(s) for s in record.read_text().splitlines()] if record.exists() else []
def clear():record.unlink(missing_ok=True)
def lockpath():
 paths=sorted((root/'.shipcraft/locks').glob('*.json'));assert len(paths)==1,paths;return paths[0]
def lock():return json.loads(lockpath().read_text())
def events():
 common=Path(git('rev-parse','--git-common-dir'));common=common if common.is_absolute() else root/common
 p=common/'shipcraft/runs.jsonl';return [json.loads(s) for s in p.read_text().splitlines()] if p.is_file() else []
def row():return [r for r in events() if r['layer']=='red'][-1]
def red(*args):return ok(binary,'red',*args)
def case_record(path,classname,name,behavior='red',binary_root=None):
 return dict(path=path,root=binary_root or path,classname=classname,name=name,behavior=behavior)
def fixture(files=None,reports=None,changed=None,filter='command',suite_root='.',tail=''):
 # Data describe the canned report independently of the declaration reader under test.
 if files is None:files={'services/cli/Cargo.toml':'[package]\nname = "demo-pkg"\n','services/cli/tests/old.rs':'fn old_ok() {}\n','services/cli/tests/api.rs':'fn target() {}\nfn guard() {}\n'}
 if reports is None:reports=[case_record('services/cli/tests/old.rs','demo-pkg::old','old_ok','pass'),case_record('services/cli/tests/api.rs','demo-pkg::api','target'),case_record('services/cli/tests/api.rs','demo-pkg::api','guard','control')]
 if changed is None:changed=['services/cli/tests/api.rs']
 git('init','-q','-b','main');git('config','user.name','Acceptance166');git('config','user.email','acceptance166@example.invalid')
 put('value166','red');put('control166','green');put('late166','off')
 put('cases166.json',json.dumps(reports));put('suite166.sh','exec '+shlex.quote(sys.executable)+' runner166.py "$@"\n')
 put('runner166.py',r'''import json,os,sys
from pathlib import Path
import xml.etree.ElementTree as E
base=Path.cwd()
def read(key):
 value=os.environ.get(key)
 if value is None:return None,None
 data=Path(value).read_bytes()
 return [os.fsdecode(x) for x in data.split(b'\0')[:-1]],data.hex()
files,fb=read('SHIPCRAFT_FILES');cases,cb=read('SHIPCRAFT_CASES');step=os.environ.get('SHIPCRAFT_STEP')
items=json.loads(Path('cases166.json').read_text());active=[c for c in items if Path(c['root']).is_file() and Path(c['path']).is_file()]
if step=='hook' and files is not None:
 selected={str(Path(p).resolve()) for p in files}
 binaries={c['root'] for c in items if str(Path(c['path']).resolve()) in selected or str(Path(c['root']).resolve()) in selected}
 active=[c for c in active if c['root'] in binaries]
with open(OBSERVER,'a') as out:out.write(json.dumps(dict(step=step,files=None if files is None else [str(Path(p).relative_to(base)) for p in files],cases=cases,files_hex=fb,cases_hex=cb,cwd=str(base),argv=sys.argv[2:],ran=[c['classname']+'::'+c['name'] for c in active],variant='nextest-0.9.152-166'))+'\n')
tree=E.Element('testsuites',name='nextest-run',tests=str(len(active)),skipped='0',failures='0',errors='0',uuid='16600000-0000-4000-8000-000000000000',timestamp='2026-12-22T17:51:46.753-03:00',time='0.008')
suites={}
for c in active:
 if Path('value166').read_text()=='omit' and c['behavior']=='red':continue
 s=suites.get(c['classname'])
 if s is None:s=E.SubElement(tree,'testsuite',name=c['classname'],tests='1',skipped='0',errors='0',failures='0');suites[c['classname']]=s
 n=E.SubElement(s,'testcase',name=c['name'],classname=c['classname'],timestamp='2026-12-22T17:51:46.753-03:00',time='0.008')
 if c['behavior']=='late' and Path('late166').read_text()=='off':E.SubElement(n,'skipped');continue
 fail=(c['behavior']=='red' and Path('value166').read_text()!='green') or (c['behavior']=='control' and Path('control166').read_text()!='green') or c['behavior']=='always' or c['behavior']=='late'
 if fail:E.SubElement(n,'failure',message="thread '"+c['name']+"' panicked at "+c['path']+':1:1',type='test failure with exit code 101').text='assertion failed: fixture166'
for s in suites.values():
 s.set('tests',str(len(s)));s.set('failures',str(len(s.findall('testcase/failure'))));s.set('skipped',str(len(s.findall('testcase/skipped'))))
tree.set('failures',str(len(tree.findall('.//failure'))));tree.set('skipped',str(len(tree.findall('.//skipped'))))
E.ElementTree(tree).write(sys.argv[1],encoding='utf-8',xml_declaration=True)
'''.replace('OBSERVER',repr(str(record))))
 for path,data in files.items():
  if path not in changed:put(str(Path(suite_root)/path),data)
 command='sh suite166.sh {junit}'+tail
 ok(binary,'init','--lang','other','--command',command,'--glob','**/tests/**')
 cfg='shipcraft_min = "0.0"\n'
 if suite_root=='.':cfg+='test_command = '+json.dumps(command)+'\ntest_globs = ["tests/**", "**/tests/**"]\nfilter = '+json.dumps(filter)+'\n'
 else:
  # Same command, run from a non-root suite, with the same relative report paths.
  for name in ('runner166.py','suite166.sh','cases166.json','value166','control166','late166'):
   put(str(Path(suite_root)/name),(root/name).read_bytes());(root/name).unlink()
  cfg+='[[suite]]\nname = "rust:integration"\nroot = '+json.dumps(suite_root)+'\ncommand = '+json.dumps(command)+'\nglobs = ["tests/**", "**/tests/**"]\nfilter = '+json.dumps(filter)+'\n'
 put('.shipcraft.toml',cfg);commit('fixture166 baseline');git('checkout','-qb','feature166');clear()
 for path in changed:put(str(Path(suite_root)/path),files[path])

def single(path='tests/api.rs',text='fn target() {}\n',classname='demo-pkg::api',name='target',manifest='[package]\nname="demo-pkg"\n',extra=None,suite_root='.'):
 files={'Cargo.toml':manifest,path:text};files.update(extra or {})
 fixture(files=files,reports=[case_record(path,classname,name)],changed=[path],suite_root=suite_root)
def opened(*args):red('--base','main',*args);commit('fixture166 RED');clear()
def green():put('value166','green');git('add','value166')
def restart(label):
 global root
 root=cw/label;root.mkdir();clear()

if case=='repro':
 fixture();red('--base','main');r=row();print('REPRO166 row:',json.dumps(r),flush=True)
 assert (r['selection'],r['fallback'])==('changed',None),r
 assert lock()['failing_at_red']==['demo-pkg::api::target'] and lock()['controls']==['demo-pkg::api::guard'],lock()
elif case=='fixture-control':
 fixture();red('--all');d=lock()
 assert d['failing_at_red']==['demo-pkg::api::target'] and d['controls']==[] and row()['fallback']=='--all',d
 assert [e['step'] for e in entries()]==['red','red'] and entries()[1]['cases']==['demo-pkg::api::target'],entries()
 assert all(e['variant']=='nextest-0.9.152-166' and e['ran']==['demo-pkg::old::old_ok','demo-pkg::api::target','demo-pkg::api::guard'] for e in entries()),entries()
 commit('fixture166 control RED');green();clear();ok(binary,'check')
 assert lock()['state']=='closed' and len(entries())==1 and entries()[0]['step']=='hook'
 # Exercise the same runner's binary selection on today's existing path map.
 restart('control-path');single(classname='tests/api.rs');red('--all');commit('fixture166 path RED');green();clear();ok(binary,'check')
 e=entries()[0];assert e['files']==['tests/api.rs'] and e['cases']==['tests/api.rs::target'] and e['ran']==['tests/api.rs::target'] and lock()['state']=='closed',e
 assert bytes.fromhex(e['files_hex'])==os.fsencode(Path(e['cwd'])/'tests/api.rs')+b'\0' and bytes.fromhex(e['cases_hex'])==b'tests/api.rs::target\0',e
 restart('control-suite');single(suite_root='rust space');red('--all')
 assert lock()['failing_at_red']==['rust:integration:demo-pkg::api::target'] and entries()[0]['cwd']==str(root/'rust space'),lock()
elif case=='root-package':
 single();red('--base','main')
 assert (row()['selection'],row()['fallback'])==('changed',None),row()
 assert lock()['failing_at_red']==['demo-pkg::api::target'] and set(lock()['files'])=={'.shipcraft.toml','tests/api.rs'},lock()
elif case=='directory-main':
 single(path='tests/suite/main.rs',classname='demo-pkg::suite');red('--base','main')
 assert row()['selection']=='changed' and row()['fallback'] is None,row()
 commit('fixture166 directory RED');green();clear();ok(binary,'check')
 assert entries()[0]['files']==['tests/suite/main.rs'] and lock()['state']=='closed',entries()
elif case=='module-holder':
 files={'Cargo.toml':'[package]\nname="demo-pkg"\n','tests/suite.rs':'mod helper;\n','tests/suite/helper.rs':'fn target() {}\n','tests/suite/other.rs':'fn other() {}\n'}
 fixture(files=files,reports=[case_record('tests/suite/helper.rs','demo-pkg::suite','helper::target',binary_root='tests/suite.rs'),case_record('tests/suite/other.rs','demo-pkg::suite','other::other','pass',binary_root='tests/suite.rs')],changed=['tests/suite/helper.rs'])
 red('--base','main');d=lock()
 assert row()['selection']=='changed' and row()['selected_files']==1 and d['cases']==['demo-pkg::suite::helper::target'],(row(),d)
 commit('fixture166 module RED');green();clear();ok(binary,'check')
 assert entries()[0]['files']==['tests/suite/helper.rs'] and entries()[0]['ran']==['demo-pkg::suite::helper::target','demo-pkg::suite::other::other'],entries()
elif case=='nested-path':
 single(name='inner::nested_fails',text='mod inner { #[test] fn nested_fails() {} }\n');red('--base','main')
 assert row()['selection']=='changed' and lock()['failing_at_red']==['demo-pkg::api::inner::nested_fails'],(row(),lock())
elif case=='package-bytes':
 fixture(files={'other folder/widget/Cargo.toml':"[package]\nname='widget-pkg'\n",'other folder/widget/tests/different_bin.rs':'fn verifies() {}\n'},reports=[case_record('other folder/widget/tests/different_bin.rs','widget-pkg::different_bin','verifies')],changed=['other folder/widget/tests/different_bin.rs'])
 red('--base','main');assert row()['selection']=='changed',row()
 commit('fixture166 names RED');green();clear();ok(binary,'check');e=entries()[0]
 assert e['files']==['other folder/widget/tests/different_bin.rs'] and e['cases']==['widget-pkg::different_bin::verifies'],e
 assert bytes.fromhex(e['files_hex'])==os.fsencode(Path(e['cwd'])/'other folder/widget/tests/different_bin.rs')+b'\0',e
elif case=='suite-root':
 single(suite_root='nested rust');red('--base','main')
 assert row()['selection']=='changed' and lock()['failing_at_red']==['rust:integration:demo-pkg::api::target'],(row(),lock())
 commit('fixture166 rooted RED');put('nested rust/value166','green');git('add','nested rust/value166');clear();ok(binary,'check')
 assert entries()[0]['files']==['tests/api.rs'] and entries()[0]['cases']==['demo-pkg::api::target'] and entries()[0]['cwd']==str(root/'nested rust'),entries()
elif case=='declaration-boundaries':
 # Positive text variants, including the explicitly textual block/string/cfg limits.
 for i,text in enumerate(('fn\ttarget() {}\n','\ufefffn\r\ntarget() {}\r\n','// fn target_more() {}\nfn target() {}','/* fn target() {} */','const S: &str = "fn target()";','#[cfg(any())] fn target() {}','fn target','!fn\v\ftarget(','éfn target(')):
  if i:restart('decl-'+str(i))
  single(text=text);red('--base','main')
  assert row()['selection']=='changed' and row()['fallback'] is None,(repr(text),row())
elif case=='unit-guard':
 single(path='tests/config.rs',classname='demo-pkg::config',name='tests::unit_ok',text='fn tests() {}\n// fn unit_ok() {}\nfn unit_ok_more() {}\nfnunit_ok() {}\nmy_fn unit_ok() {}\nfn\u00a0unit_ok() {}\nfn\u2028unit_ok() {}\nfn\u2029unit_ok() {}\n')
 red('--base','main');assert (row()['selection'],row()['fallback'])==('all','case without file') and lock()['controls']==[],(row(),lock())
 commit('fixture166 guard RED');green();clear();ok(binary,'check')
 assert entries()[0]['files'] is None and entries()[0]['cases']==['demo-pkg::config::tests::unit_ok'],entries()
elif case=='short-id':
 single(classname='demo-pkg');red('--base','main')
 assert (row()['selection'],row()['fallback'])==('all','case without file') and lock()['failing_at_red']==['demo-pkg::target'],(row(),lock())
elif case=='slash-id':
 for i,kind in enumerate(('bin/api','example/api','bench/api')):
  if i:restart('slash-'+str(i))
  single(classname='demo-pkg::'+kind);red('--base','main')
  assert row()['fallback']=='case without file' and lock()['failing_at_red']==['demo-pkg::'+kind+'::target'],(row(),lock())
elif case=='manifest-missing':
 single();(root/'Cargo.toml').unlink();red('--base','main')
 assert row()['selection']=='all' and row()['fallback']=='case without file',row()
elif case=='manifest-invalid':
 for i,data in enumerate(('[package\nname="demo-pkg"',b'[package]\nname="demo-pkg"\n#\xff','[package]\nname=17\n','[package]\nname="demo-pkg"\nname="demo-pkg"\n')):
  if i:restart('bad-manifest-'+str(i))
  single(manifest=data);red('--base','main')
  assert row()['fallback']=='case without file' and lock()['failing_at_red']==['demo-pkg::api::target'],(row(),lock())
elif case=='manifest-virtual':
 single(manifest='[workspace]\nmembers=[]\n',extra={'parent/Cargo.toml':'[package]\nname="demo-pkg"\n'});red('--base','main')
 assert row()['fallback']=='case without file',row()
elif case=='manifest-test':
 for i,manifest in enumerate(('[package]\nname="demo-pkg"\n[[test]]\nname="api"\npath="tests/api.rs"\n','test=[{name="api",path="tests/api.rs"}]\npackage={name="demo-pkg"}\n')):
  if i:restart('test-table-'+str(i))
  single(manifest=manifest);red('--base','main');assert row()['fallback']=='case without file',row()
elif case=='manifest-autotests':
 single(manifest='[package]\nname="demo-pkg"\nautotests=false\n');red('--base','main')
 assert row()['fallback']=='case without file',row()
elif case=='manifest-toml':
 for i,manifest in enumerate(("[package] # inline comment\r\nname = 'demo-pkg'\r\nautotests=true\r\n",'package = { name = "demo-pkg", autotests = true }\n',"package.name = 'demo-pkg'\n",'\ufeff[package]\nname="demo-pkg"\n','[package]\nname="demo\\u002dpkg"\n','[package]\nname="""demo-pkg"""\n')):
  if i:restart('toml-'+str(i))
  single(manifest=manifest);red('--base','main')
  assert row()['selection']=='changed' and row()['fallback'] is None,(repr(manifest),row())
elif case=='ambiguous-modules':
 single(extra={'tests/api/a.rs':'fn target() {}\n','tests/api/b.rs':'fn target() {}\n','tests/not_api.rs':'fn irrelevant() {}\n'});red('--base','main')
 assert row()['fallback']=='case without file',row()
elif case=='duplicate-packages':
 fixture(files={'a/Cargo.toml':'[package]\nname="demo-pkg"\n','b/Cargo.toml':'[package]\nname="demo-pkg"\n','a/tests/api.rs':'fn target() {}\n','b/tests/api.rs':'fn different() {}\n'},reports=[case_record('a/tests/api.rs','demo-pkg::api','target')],changed=['a/tests/api.rs'])
 red('--base','main');assert row()['fallback']=='case without file',row()
elif case=='src-collision':
 for i,text in enumerate(('mod config { fn target() {} }',b'// invalid source\xff','/* fn target() {} */')):
  if i:restart('source-'+str(i))
  single();put('src/deep/module.rs',text);red('--base','main')
  assert row()['fallback']=='case without file' and 'src/deep/module.rs' not in lock()['files'],(row(),lock())
elif case=='unreadable-module':
 # Invalid UTF-8 exercises unreadability portably, including when run as root.
 single(extra={'tests/api/helper.rs':b'// unreadable\xff'});red('--base','main')
 assert row()['fallback']=='case without file' and 'tests/api/helper.rs' in lock()['files'],(row(),lock())
elif case=='hook-files':
 fixture();opened();green();clear();commit('fixture166 GREEN');e=entries()[0]
 assert e['files']==['services/cli/tests/api.rs'] and e['cases']==['demo-pkg::api::guard','demo-pkg::api::target'],e
 assert e['ran']==['demo-pkg::api::target','demo-pkg::api::guard'] and e['step']=='hook' and lock()['state']=='closed',e
 assert bytes.fromhex(e['cases_hex'])==b'demo-pkg::api::guard\0demo-pkg::api::target\0',e
 assert [r['layer'] for r in events()][-2:]==['hook','close'],events()
elif case=='hook-control':
 fixture(files={'Cargo.toml':'[package]\nname="demo-pkg"\n','tests/api.rs':'fn target() {}\n','tests/guard.rs':'fn guard() {}\n'},reports=[case_record('tests/api.rs','demo-pkg::api','target'),case_record('tests/guard.rs','demo-pkg::guard','guard','control')],changed=['tests/api.rs','tests/guard.rs'])
 opened();green();put('control166','broken');git('add','control166');before=lockpath().read_bytes();p=run(binary,'check');e=entries()[0]
 assert e['files']==['tests/api.rs','tests/guard.rs'] and e['cases']==['demo-pkg::api::target','demo-pkg::guard::guard'],e
 assert p.returncode==1 and events()[-1]['code']=='control-failed' and lockpath().read_bytes()==before,(p.stdout,p.stderr,events())
 lines=(p.stdout+p.stderr).strip().splitlines()[-3:];assert all(l.startswith(k) for l,k in zip(lines,('shipcraft refused:','Why:','Next:'))),lines
elif case=='hook-broke':
 single(text='fn target() {}\nfn hidden() {}\n');put('cases166.json',json.dumps([case_record('tests/api.rs','demo-pkg::api','target'),case_record('tests/api.rs','demo-pkg::api','hidden','late')]))
 opened();green();put('late166','on');git('add','late166');before=lockpath().read_bytes();p=run(binary,'check')
 assert p.returncode==1 and events()[-1]['code']=='case-broke' and lockpath().read_bytes()==before,(p.stdout,p.stderr,events())
 assert entries()[0]['files']==['tests/api.rs'] and entries()[0]['cases']==['demo-pkg::api::target'],entries()
elif case=='hook-unmapped':
 fixture();reports=json.loads((root/'cases166.json').read_text());reports.append(case_record('services/cli/tests/api.rs','demo-pkg','unit_root'));put('cases166.json',json.dumps(reports))
 opened();green();ok(binary,'check');e=entries()[0]
 assert e['files'] is None and e['cases']==['demo-pkg::api::guard','demo-pkg::api::target','demo-pkg::unit_root'] and lock()['state']=='closed',e
elif case=='hook-copy':
 single();opened();green();put('Cargo.toml','[package]\nname="demo-pkg"\n# staged valid\n');git('add','Cargo.toml');put('Cargo.toml','not toml [');put('src/lib.rs','fn target() {}\n')
 clear();ok(binary,'check','--commit-msg','unused166');e=entries()[0]
 assert e['files']==['tests/api.rs'] and Path(e['cwd'])!=root and lock()['state']=='open',e
 # On a later judgment the staged invalid manifest, not the repaired tree, wins.
 put('Cargo.toml','invalid [');git('add','Cargo.toml');put('Cargo.toml','[package]\nname="demo-pkg"\n');clear();ok(binary,'check','--commit-msg','unused166');e=entries()[0]
 assert e['files'] is None and Path(e['cwd'])!=root and lock()['state']=='open',e
elif case=='filter-shipcraft':
 fixture(filter='shipcraft',tail=' cargo nextest');opened();green();clear();ok(binary,'check')
 assert entries()[0]['argv']==['cargo','nextest'] and entries()[0]['files']==['services/cli/tests/api.rs'],entries()
elif case=='support':
 fixture();put('services/cli/tests/common/mod.rs','// support\n');p=red('--base','main');d=lock()
 assert row()['selection']=='changed' and row()['selected_files']==2 and d['controls']==['demo-pkg::api::guard'],(row(),d)
 assert 'shipcraft: red did not run the tests that may use the changed support file(s): services/cli/tests/common/mod.rs; CI runs them' in p.stdout,p.stdout
 assert 'services/cli/tests/common/mod.rs' in d['files'] and d['failing_at_red']==['demo-pkg::api::target'],d
elif case=='support-only':
 fixture();commit('fixture166 existing tests');git('branch','-f','main','HEAD');put('services/cli/tests/common/mod.rs','// only support changed\n');clear();red('--base','main')
 assert row()['fallback']=='file without cases' and lock()['failing_at_red']==['demo-pkg::api::target'],(row(),lock())
elif case=='left-out':
 fixture();reports=json.loads((root/'cases166.json').read_text());reports[0]['behavior']='always';put('cases166.json',json.dumps(reports));put('.shipcraft.toml',(root/'.shipcraft.toml').read_text()+'\n# full fallback\n');p=red('--base','main');d=lock()
 assert row()['fallback']=='config changed' and row().get('unchanged_dropped')==1 and d['failing_at_red']==['demo-pkg::api::target'],(row(),d)
 assert d['controls']==['demo-pkg::api::guard'] and 'services/cli/tests/old.rs' in d['files'] and 'demo-pkg::old::old_ok' not in d['cases'],d
 assert 'shipcraft: not locked, failing in test files this RED did not change: demo-pkg::old::old_ok; CI runs them' in p.stdout,p.stdout
elif case=='all':
 fixture();reports=json.loads((root/'cases166.json').read_text());reports[0]['behavior']='always';put('cases166.json',json.dumps(reports));red('--all');d=lock()
 assert row()['fallback']=='--all' and d['failing_at_red']==['demo-pkg::api::target','demo-pkg::old::old_ok'] and d['controls']==[] and 'unchanged_dropped' not in row(),(row(),d)
elif case=='unmapped-pass':
 fixture();reports=json.loads((root/'cases166.json').read_text());reports.append(case_record('services/cli/tests/api.rs','demo-pkg','unit_ok','pass'));put('cases166.json',json.dumps(reports));p=red('--base','main');d=lock()
 assert row()['fallback']=='case without file' and d['controls']==[] and d['failing_at_red']==['demo-pkg::api::target'],(row(),d)
 assert '3 passing case(s) could not be tied to a single test file, so they are not controls' in p.stdout,p.stdout
 # Only the failing identities are given to confirmation; its map may succeed.
 assert entries()[-1]['files']==['services/cli/tests/api.rs'] and entries()[-1]['cases']==['demo-pkg::api::target'],entries()
elif case=='redo':
 fixture();opened();git('branch','-f','main','HEAD');clear();before=lockpath().read_bytes();red('--redo','--base','main');r=row()
 assert (r['selection'],r['fallback'],r['redo'])==('changed',None,True) and entries()[0]['files']==['services/cli/tests/api.rs'],(r,entries())
 assert lockpath().read_bytes()==before and lock()['controls']==['demo-pkg::api::guard'],lock()
elif case=='precedence-control':
 # Existing path/dotted readings win even when Cargo would choose another holder.
 for i,(classname,path) in enumerate((('tests/api.rs','tests/api.rs'),('tests.api','tests/api.py'))):
  if i:restart('precedence-'+str(i))
  files={'Cargo.toml':'[package]\nname="'+classname+'"\n',path:'fn existing() {}\n','tests/inner.rs':'fn target() {}\n'}
  fixture(files=files,reports=[case_record(path,classname,'inner::target')],changed=[path]);red('--base','main')
  assert row()['selection']=='changed' and lock()['failing_at_red']==[classname+'::inner::target'],(row(),lock())
  commit('fixture166 precedence RED');green();clear();ok(binary,'check')
  assert entries()[0]['files']==[path] and lock()['state']=='closed',entries()
elif case=='red-log-fails':
 fixture();log=root/'.git/shipcraft/runs.jsonl';log.unlink();log.mkdir();p=red('--base','main');d=lock()
 assert 'shipcraft: red ran the changed test files: 1 of 3' in p.stdout and d['controls']==['demo-pkg::api::guard'] and d['failing_at_red']==['demo-pkg::api::target'],(p.stdout,d)
 assert log.is_dir() and [e['step'] for e in entries()]==['red-narrowed','red'],entries()
elif case=='red-write-fails':
 fixture();folder=root/'.shipcraft/locks';folder.chmod(0o555)
 try:p=run(binary,'red','--base','main')
 finally:folder.chmod(0o755)
 assert p.returncode==2 and not list(folder.glob('*.json')) and row()['result']=='error',(p.stdout,p.stderr,row())
 assert row()['selection']=='changed' and row()['fallback'] is None and 'shipcraft: controls:' not in p.stdout,(row(),p.stdout)
elif case=='hook-missing':
 fixture();opened();put('value166','omit');git('add','value166');before=lockpath().read_bytes();p=run(binary,'check')
 assert p.returncode==1 and events()[-1]['code']=='case-missing' and lockpath().read_bytes()==before,(p.stdout,p.stderr,events())
 assert entries()[0]['files']==['services/cli/tests/api.rs'] and entries()[0]['step']=='hook',entries()
elif case=='hook-log-fails':
 fixture();opened();green();log=root/'.git/shipcraft/runs.jsonl';log.unlink();log.mkdir();ok(binary,'check')
 assert entries()[0]['files']==['services/cli/tests/api.rs'] and lock()['state']=='closed' and log.is_dir(),entries()
elif case=='docs':
 text=(source/'docs/spec.md').read_text();section=text.split('### Any runner: the RED cases as files\n',1)[1].split('### `filter`',1)[0]
 paragraph="**cargo-nextest ids map to their files (item 166).** For a command `shipcraft` does not recognize, where neither the dotted nor the path reading gives a single map, an id `<package>::<binary>::<test path>` (nextest's JUnit) maps to the one locked file of that binary that declares `fn <last part of the test path>`: the binary's root `<dir>/tests/<binary>.rs` or `<dir>/tests/<binary>/main.rs`, whose `<dir>/Cargo.toml` names that package and declares no test targets of its own, or a module file under `<dir>/tests/<binary>/`. Unit tests in `src/` map to no file and keep the full run."
 assert paragraph in section and section.index('Every suite command')<section.index(paragraph)<section.index('- [cargo-nextest case ids map to their test files (item 166)](spec/item-166.md)'),section
 assert section.index('(spec/item-165.md)')<section.index('(spec/item-166.md)'),section
 version=tomllib.loads((source/'nucleo/Cargo.toml').read_text())['package']['version']
 assert 'This contract is **'+version+'**' in text.split('## 11. Versioning',1)[1],version
else:raise AssertionError('unrouted '+case)
PY166
 pass
}
