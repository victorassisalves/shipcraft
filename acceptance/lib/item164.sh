# Item 164: spec 12139e5; public CLI, real Git, table-backed offline gh.
item164_langs() { echo core; }
item164_cases() {
 local c
 for c in add-head add-strings add-numbering add-found-on add-invalid add-revision-refusal add-folders add-overflow add-write-failure add-no-git add-root-effects close-suite close-lint close-contract close-logic close-newline-mode close-no-mechanism close-invalid close-missing close-closed close-unreadable close-symlink close-head-failure close-write-failure report-empty report-text report-json report-rounding report-gh-failure report-unreadable report-names report-no-root-folders report-invalid report-readonly docs measurement-control uninstall-control invocation fixture-control io-control; do echo "v1-164.$c"; done
}
item164_case() {
 EXPECT="item 164: ${CASE#v1-164.}"; v1_start
 must_accept 'escaped defect contract' cmd "$PY" - "${CASE#v1-164.}" "$(command -v shipcraft)" "$CW" "$ACEITE/.." <<'PY164'
import datetime,errno,itertools,json,os,re,resource,shlex,shutil,signal,stat,subprocess,sys,tomllib
from pathlib import Path
case,binary,cw,source=sys.argv[1:]
binary=str(Path(binary).resolve());cw=Path(cw).resolve();source=Path(source).resolve()
realgit=shutil.which('git');env=dict(os.environ)
for k in subprocess.check_output([realgit,'rev-parse','--local-env-vars'],text=True).splitlines()+['GIT_CEILING_DIRECTORIES']:env.pop(k,None)
env.update(GIT_OPTIONAL_LOCKS='0',GH_REPO='inherited.invalid/wrong/repo',GH_HOST='wrong.invalid')
root=cw/"record164 space 'quote";root.mkdir();os.chdir(root)
tools=cw/'tools164';tools.mkdir();table=cw/'answers164.json';calls=cw/'gh164.jsonl';gitcalls=cw/'git164.jsonl';fault=cw/'git164-fault'
P=['pr','list','--state','merged','--limit','1000','--json','number']
(tools/'gh').write_text('#!'+sys.executable+'\n'+'''import json,os,sys
from pathlib import Path
'''+f'table=Path({str(table)!r});calls=Path({str(calls)!r})\n'+'''a=sys.argv[1:]
with calls.open('a') as f:f.write(json.dumps(dict(args=a,cwd=os.getcwd(),repo=os.environ.get('GH_REPO'),host=os.environ.get('GH_HOST')))+'\\n')
r=json.loads(table.read_text()).get(json.dumps(a),{'exit':91})
sys.stdout.buffer.write(bytes.fromhex(r['raw']) if 'raw' in r else json.dumps(r.get('json')).encode())
raise SystemExit(r.get('exit',0))
''');(tools/'gh').chmod(0o755)
(tools/'git').write_text('#!'+sys.executable+'\nimport json,os,sys\nfrom pathlib import Path\na=sys.argv[1:]\ntry:\n with open('+repr(str(gitcalls))+',"a") as f:f.write(json.dumps(a)+"\\n")\nexcept OSError:pass\nf=Path('+repr(str(fault))+')\nif f.exists() and a==["rev-parse","--verify","--quiet","HEAD^{commit}"]:sys.exit(1)\nos.execv('+repr(realgit)+',['+repr(realgit)+',*a])\n');(tools/'git').chmod(0o755)
env['PATH']=str(tools)+os.pathsep+env['PATH']
def run(*args,**kw):
 kw.setdefault('env',env);kw.setdefault('cwd',root)
 p=subprocess.run(list(map(str,args)),capture_output=True,timeout=40,**kw)
 print('$',shlex.join(map(str,args)),'exit',p.returncode,repr(p.stdout),repr(p.stderr),flush=True)
 return p
def ok(*args,**kw):
 p=run(*args,**kw);assert p.returncode==0,('fixture command failed',args,p.stdout,p.stderr);return p.stdout
def git(*args,**kw):return ok(realgit,*args,**kw).decode().strip()
def put(path,data,mode=None):
 p=root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data.encode() if isinstance(data,str) else data)
 if mode is not None:p.chmod(mode)
 return p
def commit(message):
 git('add','-A');git('commit','-qm',message);return git('rev-parse','HEAD')
def snap():
 result={}
 def walk(d):
  for p in d.iterdir():
   m=p.lstat();key=str(p.relative_to(root));mode=stat.S_IMODE(m.st_mode)
   if p.is_symlink():result[key]=('link',mode,os.readlink(p))
   elif p.is_dir():result[key]=('dir',mode);walk(p)
   else:result[key]=('file',mode,p.read_bytes())
 walk(root);return result
def rows(path):return [json.loads(s) for s in path.read_text().splitlines()] if path.exists() else []
def answer(value=None,raw=None,exit=0):
 table.write_text(json.dumps({json.dumps(P):{'raw':raw.hex(),'exit':exit} if raw is not None else {'json':value if value is not None else [],'exit':exit}}));calls.unlink(missing_ok=True)
def execute(args,**kw):
 calls.unlink(missing_ok=True);gitcalls.unlink(missing_ok=True)
 return run(binary,*args,**kw)
def today():return datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
def record(n=1,cls='Quartz',kind=None,extra='',ending='\n'):
 text='from = "PR 209"\nrepro = "missing script.sh"\nclass = '+json.dumps(cls,ensure_ascii=False)+'\nfound_on = "not-validated"\ndate = "not-validated"\n'+extra
 if kind is not None:text+='[closed]\nkind = '+json.dumps(kind)+'\n'
 return put(f'.shipcraft/escapes/{n}.toml',text.rstrip('\n')+ending)
def raw_name(folder):
 # APFS refuses ill-formed UTF-8 names; exercise this reader variant wherever
 # the filesystem can represent it, while keeping every case runnable on APFS.
 try:fd=os.open(os.fsencode(folder)+b'/\xff.toml',os.O_WRONLY|os.O_CREAT,0o644)
 except OSError as e:
  if e.errno not in (errno.EPERM,errno.EILSEQ,errno.EINVAL):raise
  print('raw filename unsupported by filesystem:',e,flush=True);return False
 os.close(fd);return True
def no_file_limit():
 signal.signal(signal.SIGXFSZ,signal.SIG_IGN);resource.setrlimit(resource.RLIMIT_FSIZE,(0,0))
def installed():
 put('value','0\n');put('tests/base.case','0\n')
 put('runner.py','''import sys,xml.etree.ElementTree as E
from pathlib import Path
r=E.Element('testsuites');s=E.SubElement(r,'testsuite',name='fixture164');failed=False
for p in sorted(Path('tests').glob('*.case')):
 t=E.SubElement(s,'testcase',classname=str(p),name='value',file=str(p))
 if p.read_text()!=Path('value').read_text():E.SubElement(t,'failure',message='wrong164');failed=True
Path(sys.argv[1]).write_bytes(E.tostring(r));sys.exit(int(failed))
''')
 commit('runner164');ok(binary,'init','--lang','other','--command',shlex.quote(sys.executable)+' runner.py {junit}','--glob','tests/*.case');commit('install164')
def readable(raw):return tomllib.loads(raw.decode())
def refuse(p,what,why,next_step):
 assert p.returncode==1,(p.returncode,p.stderr)
 assert p.stdout==b'' and p.stderr==f'shipcraft refused: {what}\nWhy: {why}\nNext: {next_step}\n'.encode(),(p.stdout,p.stderr)
def add_refusal(p,reason):
 refuse(p,'escaped defect not recorded: '+reason,'an escaped defect is measured from a committed record of where it was found','fix the cause and run shipcraft escape add again')
def close_refusal(p,n,reason):
 refuse(p,f'escaped defect {n} not closed: '+reason,'an escaped defect closes once, on its own record','check the number with shipcraft report --escapes')
def usage(p):
 assert p.returncode==2 and p.stdout==b'' and p.stderr.startswith(b'shipcraft: error: invalid arguments: ') and b'; usage: ' in p.stderr,(p.returncode,p.stdout,p.stderr)
 assert p.stderr[p.stderr.index(b'usage: '):]==usage_text
 assert rows(gitcalls)==[] and rows(calls)==[],('grammar invoked git/gh',rows(gitcalls),rows(calls))
# Usage is an existing public fixed point, read from the earlier battery, not implementation.
s121=(source/'acceptance/lib/item121.sh').read_text();usage_text=__import__('ast').literal_eval(next(l.split('=',1)[1] for l in s121.splitlines() if l.startswith('usage='))).encode()
A=['escape','add','--from','PR 209','--repro','missing script.sh','--class','Quartz']
git('init','-q','-b','main');git('config','user.name','Fixture164');git('config','user.email','fixture164@example.invalid');git('config','gc.auto','0');git('config','maintenance.auto','false')
put('base','base164\n');sha=commit('base164');git('remote','add','origin','git@github.example164:acme/escapes.git');answer()
# Exact routing only. Each arm owns its observations and expected output.
if case=='add-head':
 before=snap();d1=today();p=execute(A);d2=today()
 assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 1 recorded in .shipcraft/escapes/1.toml; commit it\n' and p.stderr==b'',(p.returncode,p.stdout,p.stderr)
 raw=(root/'.shipcraft/escapes/1.toml').read_bytes();data=readable(raw)
 assert data==dict(zip(['from','repro','class','found_on','date'],['PR 209','missing script.sh','Quartz',sha,data['date']])) and data['date'] in (d1,d2),data
 assert raw.splitlines()[0]==b'# Escaped defect 1. Close it with `shipcraft escape close 1` and the mechanism that stops it from coming back.' and len(raw.splitlines())==6 and raw.endswith(b'\n'),raw
 assert [l.split(b' = ')[0] for l in raw.splitlines()[1:]]==[b'from',b'repro',b'class',b'found_on',b'date'],raw
 assert {k:v for k,v in snap().items() if k not in ('.shipcraft','.shipcraft/escapes','.shipcraft/escapes/1.toml')}==before
elif case=='add-strings':
 values=['PR \' "209" \\ é雪','not opened/"case" \\ 雪.sh','é'*150]
 for flags in itertools.permutations([['--from',values[0]],['--repro',values[1]],['--class',values[2]]]):
  n=len(list((root/'.shipcraft/escapes').glob('*.toml')))+1 if (root/'.shipcraft/escapes').exists() else 1
  p=execute(['escape','add',*sum(flags,[])]);assert p.returncode==0,p.stderr
  raw=(root/f'.shipcraft/escapes/{n}.toml').read_bytes();data=readable(raw)
  assert [data[k] for k in ('from','repro','class')]==values and data['found_on']==sha and len(raw.splitlines())==6
elif case=='add-numbering':
 p=execute(A);assert p.returncode==0,p.stderr
 first=(root/'.shipcraft/escapes/1.toml').read_bytes();p=execute(A);assert p.returncode==0 and b'2 recorded' in p.stdout
 folder=root/'.shipcraft/escapes';put('.shipcraft/escapes/7.toml','unreadable');put('.shipcraft/escapes/007.toml','ignored');put('.shipcraft/escapes/0.toml','ignored');put('.shipcraft/escapes/notes.md','ignored');put('.shipcraft/escapes/10000000000000000000.toml','ignored');(folder/'12.toml').mkdir();os.symlink('absent',folder/'11.toml');raw_name(folder)
 p=execute(A);assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 13 recorded in .shipcraft/escapes/13.toml; commit it\n',p.stderr
 assert (folder/'1.toml').read_bytes()==first and (folder/'12.toml').is_dir()
elif case=='add-found-on':
 put('base','next164\n');head=commit('second164');p=execute([*A,'--found-on',sha[:9]])
 assert p.returncode==0 and readable((root/'.shipcraft/escapes/1.toml').read_bytes())['found_on']==sha and sha!=head,p.stderr
elif case=='add-invalid':
 bad=[['escape','add','--from','x','--class','q'],[*A,'--from','again'],[*A,'extra'],[*A,'--found-on'],['escape','other']]
 for value in ('','line\nnext','line\rnext','x\t','x\0','x\x7f','--flag','é'*151):
  if '\0' not in value:bad.append(['escape','add','--from',value,'--repro','p','--class','q'])
 for args in bad:
  before=snap();p=execute(args);usage(p);assert snap()==before
elif case=='add-revision-refusal':
 blob=git('rev-parse','HEAD:base')
 for rev in ('missing164',blob):
  before=snap();p=execute([*A,'--found-on',rev]);add_refusal(p,rev+' is not a commit');assert snap()==before
 git('checkout','--orphan','empty164');git('rm','-q','--cached','base');before=snap();p=execute(A);add_refusal(p,'HEAD is not a commit');assert snap()==before
elif case=='add-folders':
 external=cw/'external164';external.mkdir()
 for name in ('.shipcraft','.shipcraft/escapes'):
  for variant in ('file','link','dangling'):
   path=root/name;path.parent.mkdir(parents=True,exist_ok=True)
   if variant=='file':path.write_text('preserve164')
   else:path.symlink_to(external if variant=='link' else cw/'absent164')
   before=snap();p=execute(A);add_refusal(p,name+' is not a folder');assert snap()==before and list(external.iterdir())==[];path.unlink()
elif case=='add-overflow':
 put('.shipcraft/escapes/9999999999999999999.toml','anything');before=snap();p=execute(A);add_refusal(p,'no record number left');assert snap()==before
elif case=='add-write-failure':
 for existing in (False,True):
  if existing:(root/'.shipcraft/escapes').mkdir(parents=True)
  before=snap();p=execute(A,preexec_fn=no_file_limit)
  assert p.returncode==1 and p.stderr.startswith(b'shipcraft refused: escaped defect not recorded: .shipcraft/escapes/1.toml: '),(p.returncode,p.stderr)
  assert p.stderr.splitlines()[1:]==[b'Why: an escaped defect is measured from a committed record of where it was found',b'Next: fix the cause and run shipcraft escape add again'] and p.stdout==b''
  assert snap()==before,'failed add left a partial file or newly-created folder'
elif case=='add-no-git':
 outside=cw/'outside164';outside.mkdir();before=snap();p=execute(A,cwd=outside)
 refuse(p,'this directory is not in a git repository','shipcraft stores the RED contract in git so CI checks the same thing as the local machine','run `git init` (or enter the repository) and try again')
 assert list(outside.iterdir())==[] and snap()==before
elif case=='add-root-effects':
 put('.shipcraft.toml',b'invalid\xff');sub=root/'packages/deep';sub.mkdir(parents=True);put('staged','staged164');git('add','staged');before=snap();p=execute(A,cwd=sub)
 assert p.returncode==0,p.stderr
 after=snap();assert {k:v for k,v in after.items() if k not in ('.shipcraft','.shipcraft/escapes','.shipcraft/escapes/1.toml')}==before
 assert not (sub/'.shipcraft').exists() and not rows(calls)
elif case=='close-suite':
 path=record(extra='# retain comment164\nextra = 17\n');old=path.read_bytes();d1=today();p=execute(['escape','close','1','--test','case "雪" \\','--suite','absent suite.sh']);d2=today()
 assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 1 closed by suite-case; commit .shipcraft/escapes/1.toml\n' and p.stderr==b'',p.stderr
 raw=path.read_bytes();data=readable(raw)['closed'];assert raw.startswith(old+b'\n[closed]\n') and data==dict(kind='suite-case',path='absent suite.sh',test='case "雪" \\',date=data['date'],sha=sha) and data['date'] in (d1,d2) and raw.endswith(b'\n')
 assert [l.split(b' = ')[0] for l in raw[len(old):].splitlines()]==[b'',b'[closed]',b'kind',b'path',b'test',b'date',b'sha'] and not rows(calls)
elif case=='close-lint':
 path=record();old=path.read_bytes();before=snap();d1=today();p=execute(['escape','close','1','--lint','ban "x" \\ 雪']);d2=today()
 assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 1 closed by lint-ban; commit .shipcraft/escapes/1.toml\n' and p.stderr==b'',p.stderr
 raw=path.read_bytes();data=readable(raw)['closed'];assert raw.startswith(old+b'\n[closed]\n') and data==dict(kind='lint-ban',rule='ban "x" \\ 雪',date=data['date'],sha=sha) and data['date'] in (d1,d2)
 assert [l.split(b' = ')[0] for l in raw[len(old):].splitlines()]==[b'',b'[closed]',b'kind',b'rule',b'date',b'sha'] and raw.endswith(b'\n')
 assert {k:v for k,v in snap().items() if k!='.shipcraft/escapes/1.toml'}=={k:v for k,v in before.items() if k!='.shipcraft/escapes/1.toml'}
elif case=='close-contract':
 path=record();old=path.read_bytes();d1=today();p=execute(['escape','close','1','--section','§ "雪"','--contract','absent file.md']);d2=today()
 assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 1 closed by contract-rule; commit .shipcraft/escapes/1.toml\n' and p.stderr==b'',p.stderr
 raw=path.read_bytes();data=readable(raw)['closed'];assert raw.startswith(old+b'\n[closed]\n') and data==dict(kind='contract-rule',file='absent file.md',section='§ "雪"',date=data['date'],sha=sha) and data['date'] in (d1,d2)
 assert [l.split(b' = ')[0] for l in raw[len(old):].splitlines()]==[b'',b'[closed]',b'kind',b'file',b'section',b'date',b'sha'] and raw.endswith(b'\n')
elif case=='close-logic':
 path=record();old=path.read_bytes();d1=today();p=execute(['escape','close','1','--item-logic','reason \' " \\ 雪']);d2=today()
 assert p.returncode==0 and p.stdout==b'shipcraft: escaped defect 1 closed by item-logic; commit .shipcraft/escapes/1.toml\n' and p.stderr==b'',p.stderr
 raw=path.read_bytes();data=readable(raw)['closed'];assert raw.startswith(old+b'\n[closed]\n') and data==dict(kind='item-logic',reason='reason \' " \\ 雪',date=data['date'],sha=sha) and data['date'] in (d1,d2)
 assert [l.split(b' = ')[0] for l in raw[len(old):].splitlines()]==[b'',b'[closed]',b'kind',b'reason',b'date',b'sha'] and raw.endswith(b'\n')
elif case=='close-newline-mode':
 path=record(ending='');path.chmod(0o751);old=path.read_bytes();p=execute(['escape','close','1','--lint','rule164'])
 assert p.returncode==0,p.stderr
 assert path.read_bytes().startswith(old+b'\n\n[closed]\n') and stat.S_IMODE(path.stat().st_mode)==0o751
 assert set(p.name for p in path.parent.iterdir())=={'1.toml'}
elif case=='close-no-mechanism':
 outside=cw/'outside164';outside.mkdir()
 for cwd in (root,outside):
  before=snap();p=execute(['escape','close','9999999999999999999'],cwd=cwd)
  refuse(p,'escaped defect 9999999999999999999 not closed: no mechanism named','an escaped defect closes only when something executable stops it from coming back','name one: --suite <path> --test <name>, --lint <rule>, --contract <file> --section <section>, or --item-logic <reason>')
  assert snap()==before and rows(gitcalls)==[] and rows(calls)==[]
elif case=='close-invalid':
 record();before=snap()
 bad=[['escape','close',n,'--lint','r'] for n in ('0','01','10000000000000000000','+1','١','1\n')]
 bad += [['escape','close','1',*tail] for tail in (['--suite','s'],['--test','t'],['--contract','f'],['--section','s'],['--lint','r','--item-logic','q'],['--lint','r','--lint','q'],['--suite','s','--test',''],['--lint','--flag'],['--lint','a\rb'],['--item-logic','x'*301])]
 for args in bad:p=execute(args);usage(p);assert snap()==before
elif case=='close-missing':
 for variant in ('absent','directory','folder-file'):
  path=root/'.shipcraft/escapes/1.toml'
  if variant=='directory':path.mkdir(parents=True)
  if variant=='folder-file':path.rmdir();path.parent.rmdir();path.parent.write_text('preserve164')
  before=snap();p=execute(['escape','close','1','--lint','r'])
  reason={ 'absent':'.shipcraft/escapes/1.toml not found','directory':'.shipcraft/escapes/1.toml is not a regular file','folder-file':'.shipcraft/escapes is not a folder'}[variant]
  close_refusal(p,1,reason);assert snap()==before
elif case=='close-closed':
 for kind in ('suite-case','lint-ban','contract-rule','item-logic'):
  record(kind=kind);before=snap();p=execute(['escape','close','1','--lint','r']);close_refusal(p,1,'it is closed already');assert snap()==before
elif case=='close-unreadable':
 path=record();valid=path.read_bytes()
 for raw in (b'\xff',b'from = [',valid+b'class="duplicate"\n',valid.replace(b'class = "Quartz"',b'class = 7'),valid.replace(b'repro = "missing script.sh"\n',b''),valid+b'[closed]\nkind="unknown"\n',valid.replace(b'Quartz',b'bad\\tclass')):
  path.write_bytes(raw);before=snap();p=execute(['escape','close','1','--lint','r']);close_refusal(p,1,'.shipcraft/escapes/1.toml is not a readable record');assert snap()==before
 # toml 0.9 accepts a leading BOM itself; do not impose Python's BOM rule.
 for raw in (b'\xef\xbb\xbf'+valid,valid.replace(b'\n',b'\r\n')):
  path.write_bytes(raw);p=execute(['escape','close','1','--lint','r']);assert p.returncode==0 and path.read_bytes().startswith(raw+b'\n[closed]\n'),p.stderr
elif case=='close-symlink':
 external=cw/'external164.toml';external.write_bytes(record().read_bytes());path=root/'.shipcraft/escapes/1.toml';path.unlink();path.symlink_to(external);before=snap();old=external.read_bytes();p=execute(['escape','close','1','--lint','r']);close_refusal(p,1,'.shipcraft/escapes/1.toml is not a regular file');assert snap()==before and external.read_bytes()==old
elif case=='close-head-failure':
 record();git('checkout','--orphan','empty164');before=snap();p=execute(['escape','close','1','--lint','r']);close_refusal(p,1,'HEAD is not a commit');assert snap()==before
elif case=='close-write-failure':
 record();before=snap();p=execute(['escape','close','1','--lint','r'],preexec_fn=no_file_limit)
 assert p.returncode==1 and p.stderr.startswith(b'shipcraft refused: escaped defect 1 not closed: .shipcraft/escapes/1.toml: '),(p.returncode,p.stderr)
 assert p.stdout==b'' and p.stderr.splitlines()[1:]==[b'Why: an escaped defect closes once, on its own record',b'Next: check the number with shipcraft report --escapes'] and snap()==before
elif case=='report-empty':
 before=snap();p=execute(['report','--escapes'])
 assert p.returncode==0 and p.stderr==b'' and p.stdout==b'escaped defects: 0 (0 open, 0 closed)\nper 10 merged PRs: no merged PR\nclosed by: suite-case 0, lint-ban 0, contract-rule 0, item-logic 0\n',(p.returncode,p.stdout,p.stderr)
 assert snap()==before and rows(calls)==[dict(args=P,cwd=str(root),repo='github.example164/acme/escapes',host='github.example164')]
elif case=='report-text':
 for n,cls,kind in ((1,' Quartz',None),(2,'Quartz','suite-case'),(3,'Quartz','lint-ban'),(4,' quartz','contract-rule'),(5,' quartz','item-logic'),(6,' Quartz',None)):record(n,cls,kind)
 answer([{'number':7},{'number':10},{'number':7},{'number':2}]);p=execute(['report','--escapes'])
 assert p.returncode==0 and p.stderr==b'' and p.stdout==b'escaped defects: 6 (2 open, 4 closed)\nper 10 merged PRs: 20.0 (6 in 3 merged PRs)\nclosed by: suite-case 1, lint-ban 1, contract-rule 1, item-logic 1\nclass  Quartz: 2 (2 open)\nclass  quartz: 2 (0 open)\nclass Quartz: 2 (0 open)\n',(p.returncode,p.stdout,p.stderr)
 assert len(rows(calls))==1 and rows(calls)[0]['args']==P
elif case=='report-json':
 for n,cls,kind in ((1,'Z',None),(2,'é','suite-case'),(3,'A','lint-ban'),(4,'é','contract-rule'),(5,'Z','item-logic'),(6,'Z',None)):record(n,cls,kind)
 answer([{'number':1},{'number':2},{'number':3},{'number':4}]);p=execute(['report','--json','--escapes'])
 assert p.returncode==0 and p.stderr==b'' and len(p.stdout.splitlines())==1,(p.returncode,p.stdout,p.stderr)
 assert json.loads(p.stdout)==dict(kind='escapes',total=6,open=2,closed=4,merged_prs=4,per_10_prs='15.0',merged_prs_not_read=None,closed_by={'suite-case':1,'lint-ban':1,'contract-rule':1,'item-logic':1},classes=[dict(zip(['class','total','open'],v)) for v in [('Z',3,2),('é',2,0),('A',1,0)]],not_read=[])
 assert len(rows(calls))==1
elif case=='report-rounding':
 record()
 for n,rate in ((3,'3.3'),(4,'2.5'),(80,'0.1'),(400,'0.0'),(16,'0.6')):
  answer([{'number':i+1} for i in range(n)]);p=execute(['report','--escapes']);assert p.returncode==0 and p.stdout.splitlines()[1]==f'per 10 merged PRs: {rate} (1 in {n} merged PRs)'.encode(),p.stdout
  p=execute(['report','--escapes','--json']);assert p.returncode==0 and json.loads(p.stdout)['per_10_prs']==rate
 answer();p=execute(['report','--escapes','--json']);assert p.returncode==0 and json.loads(p.stdout)['per_10_prs'] is None and json.loads(p.stdout)['merged_prs']==0
elif case=='report-gh-failure':
 record()
 for raw,rc,reason in ((b'[]',7,'gh failed'),(b'{}',0,'unreadable answer from gh'),(b'[{"number":true}]',0,'unreadable answer from gh')):
  answer(raw=raw,exit=rc);p=execute(['report','--escapes']);assert p.returncode==0 and p.stdout==('escaped defects: 1 (1 open, 0 closed)\nper 10 merged PRs: not read ('+reason+')\nclosed by: suite-case 0, lint-ban 0, contract-rule 0, item-logic 0\nclass Quartz: 1 (1 open)\n').encode(),p.stdout
  p=execute(['report','--escapes','--json']);assert p.returncode==0;data=json.loads(p.stdout);assert data['total']==1 and data['merged_prs'] is None and data['per_10_prs'] is None and data['merged_prs_not_read']==reason
elif case=='report-unreadable':
 path=record();valid=path.read_bytes();record(2,'ok',extra='unknown = [1,2]\n')
 put('.shipcraft/escapes/3.toml',b'\xef\xbb\xbf'+valid);put('.shipcraft/escapes/4.toml',valid.replace(b'\n',b'\r\n'));record(5,'雪\u2028\u2029');put('.shipcraft/escapes/6.toml',valid+b'closed = {kind = "lint-ban", extra = 7}\n');put('.shipcraft/escapes/7.toml',valid.replace(b'PR 209',b'').replace(b'missing script.sh',b'').replace(b'Quartz',b''))
 bad=[b'\xff',b'from=[',valid+b'class="duplicate"\n',valid.replace(b'found_on = "not-validated"',b'found_on = 7'),valid.replace(b'date = "not-validated"\n',b''),valid+b'closed=7\n',valid+b'[closed]\nkind="unknown"\n',valid+b'[closed]\nkind=7\n',valid.replace(b'Quartz',b'bad\\rclass')]
 for i,raw in enumerate(bad):put(f'.shipcraft/escapes/{10+i}.toml',raw)
 p=execute(['report','--escapes','--json']);assert p.returncode==0,(p.returncode,p.stderr)
 data=json.loads(p.stdout);assert data['total']==7 and data['open']==6 and data['closed']==1 and data['not_read']==[f'{10+i}.toml' for i in range(len(bad))],data
 p=execute(['report','--escapes']);assert p.returncode==0 and p.stdout.splitlines()[-1]==('not read: '+', '.join(f'{10+i}.toml' for i in range(len(bad)))).encode()
elif case=='report-names':
 path=record();folder=path.parent
 for name in ('007.toml','0.toml','notes.md','10000000000000000000.toml'):put('.shipcraft/escapes/'+name,'not TOML')
 raw_name(folder)
 (folder/'12.toml').mkdir();(folder/'11.toml').symlink_to(path);(folder/'13.toml').symlink_to('absent');put('.shipcraft/escapes/10.toml','bad');put('.shipcraft/escapes/2.toml','bad')
 p=execute(['report','--escapes','--json']);assert p.returncode==0,(p.returncode,p.stderr)
 data=json.loads(p.stdout);assert data['total']==1 and data['not_read']==['2.toml','10.toml'],data
elif case=='report-no-root-folders':
 outside=cw/'outside164';outside.mkdir();p=execute(['report','--escapes'],cwd=outside)
 assert p.returncode==0 and p.stdout==b'escaped defects not read: no git repository found\n' and p.stderr==b'' and rows(calls)==[],(p.returncode,p.stdout,p.stderr)
 p=execute(['report','--escapes','--json'],cwd=outside);assert p.returncode==0 and json.loads(p.stdout)==dict(kind='escapes_not_read',reason='no git repository found')
 for name in ('.shipcraft','.shipcraft/escapes'):
  path=root/name;path.parent.mkdir(parents=True,exist_ok=True);path.symlink_to(cw/'absent164');before=snap()
  p=execute(['report','--escapes']);assert p.returncode==0 and p.stdout==f'escaped defects not read: {name} is not a folder\n'.encode() and not rows(calls)
  p=execute(['report','--json','--escapes']);assert p.returncode==0 and json.loads(p.stdout)==dict(kind='escapes_not_read',reason=name+' is not a folder') and snap()==before and not rows(calls);path.unlink()
elif case=='report-invalid':
 record();before=snap()
 for args in (['--escapes','--findings'],['--github','--escapes'],['--escapes','--since','7'],['--escapes','--escapes'],['--escapes','--json','--json'],['--escapes','--other']):
  p=execute(['report',*args]);usage(p);assert snap()==before
elif case=='report-readonly':
 record();put('.shipcraft.toml',b'broken\xff');put('.git/shipcraft/runs.jsonl','not read164\n');sub=root/'nested';sub.mkdir();before=snap();p=execute(['report','--escapes','--json'],cwd=sub)
 assert p.returncode==0,(p.returncode,p.stderr)
 assert json.loads(p.stdout)['total']==1 and snap()==before and len(rows(calls))==1
 assert all(a==['remote','get-url','origin'] or a==['config','--get','remote.origin.url'] for a in rows(gitcalls)),rows(gitcalls)
elif case=='docs':
 text=(source/'docs/spec.md').read_text();manifest=tomllib.loads((source/'nucleo/Cargo.toml').read_text());p=execute(['help'])
 assert p.returncode==0 and p.stdout==usage_text and p.stderr in (b'',b'shipcraft: next step (required): run `shipcraft init` at the repository root to set up Shipcraft; until init runs, Shipcraft checks none of your commits; if init refuses, follow its Next line\n'),(p.stdout,p.stderr)
 assert text.index('| `report --findings')<text.index('| `escape add')<text.index('| `escape close')<text.index('| `report --escapes')
 for code in ('escape-no-mechanism','escape-not-closed','escape-not-recorded'):assert '| `'+code+'` |' in text
 assert '(spec/item-164.md)' in text and '`shipcraft escape add` records an escaped defect in `.shipcraft/escapes/<n>.toml`' in text
 assert 'This contract is **'+manifest['package']['version']+'**' in text.split('## 11. Versioning',1)[1]
elif case=='measurement-control':
 installed();record();commit('committed escape164');git('checkout','-qb','change164');put('tests/new.case','1\n');p=execute(['red','--base','main'])
 assert p.returncode==0,p.stderr
 locks=list((root/'.shipcraft/locks').glob('*.json'));assert len(locks)==1;lock=json.loads(locks[0].read_text());assert lock['state']=='open' and len(lock['failing_at_red'])==1 and 'new.case' in lock['failing_at_red'][0],lock
 commit('RED fixture164');p=execute(['ci','--base','main']);assert p.returncode==0 and rows(root/'.git/shipcraft/runs.jsonl')[-1]['result']=='passed' and json.loads(locks[0].read_text())['state']=='open',(p.stdout,p.stderr)
 assert readable((root/'.shipcraft/escapes/1.toml').read_bytes())['class']=='Quartz'
elif case=='uninstall-control':
 installed();path=record();old=path.read_bytes();p=execute(['uninstall']);assert p.returncode==0,p.stderr
 assert path.read_bytes()==old and b'shipcraft: left .shipcraft/escapes/1.toml: not a file init or red writes; remove it by hand\n' in p.stdout and not (root/'.shipcraft.toml').exists(),p.stdout
elif case=='invocation':
 target=root/'node_modules/shipcraft/bin/shipcraft';target.parent.mkdir(parents=True);shutil.copy2(binary,target)
 link=root/'node_modules/.bin/shipcraft';link.parent.mkdir(parents=True);link.symlink_to('../shipcraft/bin/shipcraft');put('package.json','{"name":"fixture164","devDependencies":{"shipcraft":"*"}}')
 for pnpm,prefix in ((False,'npx -- '),(True,'pnpm exec ')):
  if pnpm:put('pnpm-lock.yaml','present164');put('pnpm-tool','unused')
  # item146 uses an executable pnpm on PATH for routing.
  if pnpm:(tools/'pnpm').write_text('#!/bin/sh\nexit 97\n');(tools/'pnpm').chmod(0o755)
  p=run(target,*A,'--found-on','missing164');assert p.returncode==1 and p.stderr.splitlines()[-1]==('Next: fix the cause and run '+prefix+'shipcraft escape add again').encode(),p.stderr
  p=run(target,'escape','close','7','--lint','r');assert p.returncode==1 and p.stderr.splitlines()[-1]==('Next: check the number with '+prefix+'shipcraft report --escapes').encode(),p.stderr
elif case=='fixture-control':
 # Same table, observer, snapshot and CLI runner as the feature arms: distinctive
 # existing findings output proves the fake gh path rather than a generic notice.
 Q=['api','--paginate','--slurp','repos/{owner}/{repo}/issues/164/comments?per_page=100']
 table.write_text(json.dumps({json.dumps(P):{'json':[{'number':164}]},json.dumps(Q):{'json':[[{'body':'**shipcraft: review executed by codex, on this machine**\n## Blocking 1 Quartz164 fixture\nLocation: control164.py:17'}]]}}))
 before=snap();p=execute(['report','--findings','--json'])
 assert p.returncode==0 and p.stderr==b'' and [json.loads(l) for l in p.stdout.splitlines()]==[{'kind':'finding','pr':164,'class':'Other','class_source':None,'title':'Quartz164 fixture','location':'control164.py:17'}],(p.returncode,p.stdout,p.stderr)
 assert [r['args'] for r in rows(calls)]==[P,Q] and all(r['cwd']==str(root) and r['repo']=='github.example164/acme/escapes' and r['host']=='github.example164' for r in rows(calls))
 assert snap()==before and rows(gitcalls)==[['remote','get-url','origin']],rows(gitcalls)
 path=record(extra='extra = 17\n');assert readable(path.read_bytes())=={'from':'PR 209','repro':'missing script.sh','class':'Quartz','found_on':'not-validated','date':'not-validated','extra':17}
 created=raw_name(path.parent);assert (b'\xff.toml' in os.listdir(os.fsencode(path.parent)))==created
 fault.touch();p=run(tools/'git','rev-parse','--verify','--quiet','HEAD^{commit}');assert p.returncode==1;fault.unlink();p=run(tools/'git','rev-parse','--verify','--quiet','HEAD^{commit}');assert p.returncode==0 and p.stdout.decode().strip()==sha
 logged=gitcalls.read_bytes();p=run(tools/'git','rev-parse','--verify','--quiet','HEAD^{commit}',preexec_fn=no_file_limit)
 assert p.returncode==0 and p.stdout==(sha+'\n').encode() and p.stderr==b'' and gitcalls.read_bytes()==logged,'failed observer append must still delegate to Git'
 installed();put('tests/control.case','1\n');out=cw/'runner164.xml';p=run(sys.executable,'runner.py',out);assert p.returncode==1
 tree=__import__('xml.etree.ElementTree',fromlist=['parse']).parse(out);assert tree.find('.//testcase[@file="tests/control.case"]/failure') is not None and tree.find('.//testcase[@file="tests/base.case"]/failure') is None
elif case=='io-control':
 # Exercise the exact preexec fault through a real child before using it for
 # add/close: opening succeeds, writing fails, independent of root/chmod.
 probe=cw/'limit164';p=run(sys.executable,'-c','import sys; open(sys.argv[1],"wb",buffering=0).write(b"fault164")',probe,preexec_fn=no_file_limit)
 assert p.returncode==1 and probe.exists() and probe.read_bytes()==b'' and b'OSError' in p.stderr,(p.returncode,p.stderr)
 gitcalls.unlink(missing_ok=True)
 p=run(tools/'git','rev-parse','--show-toplevel',preexec_fn=no_file_limit)
 assert p.returncode==0 and p.stdout==(str(root)+'\n').encode() and p.stderr==b'' and gitcalls.read_bytes()==b'','root discovery must survive an unwritable observer log'
 p=run(tools/'git','rev-parse','--verify','--quiet','HEAD^{commit}',preexec_fn=no_file_limit)
 assert p.returncode==0 and p.stdout==(sha+'\n').encode() and p.stderr==b'' and gitcalls.read_bytes()==b'','commit resolution must survive an unwritable observer log'
 before=snap();p=execute(['--version'],preexec_fn=no_file_limit);version=tomllib.loads((source/'nucleo/Cargo.toml').read_text())['package']['version'];assert p.returncode==0 and re.fullmatch(rb'shipcraft '+re.escape(version.encode())+rb' \([0-9a-f]{12}\)\n',p.stdout) and snap()==before,(p.returncode,p.stdout,p.stderr)
else:raise AssertionError('unrouted '+case)
PY164
 pass
}
