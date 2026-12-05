# Item 161: changed spec files through the public, byte-captured reviewer input.
item161_langs() { echo core; }
item161_cases() {
  local c
  for c in carry-local carry-pr selection rename-delete duplicate duplicate-dot bytes substitutions no-spec git-fail invalid-type invalid-glob minimum publish-fail absent-before absent-after empty-before empty-after control-proxy precedence version; do
    echo "v1-161.$c"
  done
}
item161_case() {
  EXPECT="item 161: ${CASE#v1-161.}"
  v1_start codex
  CFGS='execution|ci|"off"
execution|review|"local"
review|spec|"docs/spec-produto.md"'
  pr_main
  [ "$CASE" != v1-161.publish-fail ] || i82_publish_fail
  must_accept 'item 161 public contract' cmd "$PY" - "${CASE#v1-161.}" "$(command -v shipcraft)" "$ST" "$CB" "$CW" "$ACEITE/.." <<'PY161'
import json,os,re,shutil,subprocess,sys
from pathlib import Path
case,binary,st,cb,cw,source=sys.argv[1:];binary=str(Path(binary).resolve());st=Path(st);cb=Path(cb);cw=Path(cw);source=Path(source)
def run(*args):
 p=subprocess.run(list(map(str,args)),input=b'',capture_output=True,timeout=90)
 print('$',repr(args),'rc',p.returncode,repr(p.stdout[:600]),repr(p.stderr[:600]),flush=True)
 return p
def git(*args):
 p=run('git',*args);assert p.returncode==0,('fixture git',args,p.stderr)
 return p.stdout.decode().strip()
def snap(message):
 git('add','-A');tree=git('write-tree');sha=git('commit-tree',tree,'-p','HEAD','-m',message);git('update-ref','HEAD',sha);return sha
def write(path,content):
 p=Path(path);p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(content)
def data(p):return [json.loads(s) for s in p.read_text().splitlines()] if p.is_file() else []
def calls():return data(st/'reviewer.calls.jsonl')
def rows():return [r for r in data(Path('.git/shipcraft/runs.jsonl')) if r['layer']=='review']
def invoke():
 if kind=='pr':return run(binary,'pr','--title','Title161','--body',cw/'body.md')
 return run(binary,'review')
def configure(value,minimum='running',extra=''):
 s=re.sub(r'(?m)^shipcraft_min\s*=.*\n','',original)
 if minimum=='running':minimum=floor
 if minimum is not None:s='shipcraft_min = '+json.dumps(minimum)+'\n'+s
 if value is not None:s=s.replace('[review]\n','[review]\nspec_files = '+value+'\n',1)
 Path('.shipcraft.toml').write_text(s+extra)
def config_base():
 # Both public review forms judge origin/main's config, not dirty working text.
 config=Path('.shipcraft.toml').read_bytes()
 git('checkout','--',path);git('checkout','-q','main')
 Path('.shipcraft.toml').write_bytes(config);snap('base validation161')
 git('push','-q','--force','origin','main');git('fetch','-q','origin')
 git('checkout','-q','feature/spec161');Path('.shipcraft.toml').write_bytes(config);snap('head validation161')
 (st/'sha').write_text(git('rev-parse','HEAD')+'\n')
def proxy():
 real=shutil.which('git');p=cb/'git'
 p.write_text('#!'+sys.executable+'\n'+'''import json,os,sys
from pathlib import Path
st=Path('''+repr(str(st))+''');a=sys.argv[1:]
with (st/'git161.calls').open('a') as f:f.write(json.dumps(a)+'\\n')
fault=(st/'fault161').read_text() if (st/'fault161').exists() else ''
diff='diff' in a and '--name-only' in a and '--no-renames' in a and '-z' in a
lookup='ls-tree' in a and any('item161.md' in x for x in a)
read=any(x in ('show','cat-file') for x in a) and any('item161.md' in x for x in a)
if (fault=='diff' and diff) or (fault=='lookup' and lookup) or (fault=='read' and read):
 (st/'hit161').write_text(fault);print('git161 deliberate failure',file=sys.stderr);raise SystemExit(92)
os.execv('''+repr(real)+''',['''+repr(real)+''',*a])
''');p.chmod(0o755)
def payload():
 raw=bytes.fromhex((st/'brief161.hex').read_text().splitlines()[-1])
 return raw.split(b'## The spec of the project\n\n',1)[1].split(b'\n## The diff\n',1)[0]
def refused(p):
 assert p.returncode==1 and not calls(),(p.returncode,calls())
 ls=[s for s in (p.stdout+p.stderr).decode().splitlines() if s.strip()][-3:]
 assert len(ls)==3 and ls[0].startswith('shipcraft refused:') and ls[1].startswith('Why:') and ls[2].startswith('Next:'),ls
 # Review config failures precede a review row; check supplies the measured code.
 with Path('.shipcraft.toml').open('a') as f:f.write('\n# staged161\n')
 git('add','.shipcraft.toml');check=run(binary,'check')
 hooks=[r for r in data(Path('.git/shipcraft/runs.jsonl')) if r['layer']=='hook']
 assert check.returncode==1 and hooks[-1]['code']=='config-invalid',(check.stderr,hooks)
 git('reset','-q','HEAD','--','.shipcraft.toml');git('checkout','--','.shipcraft.toml')
 return '\n'.join(ls)
# Instrument the existing agent's public brief-file read; avoid universal-newline conversion.
agent=cb/'codex';s=agent.read_text();needle='files[piece] = f.read()';assert s.count(needle)==1
s=s.replace(needle,needle+"\n                    if piece.endswith('/brief.md'):\n                        with open(piece, 'rb') as raw:\n                            with open(os.path.join(ST, 'brief161.hex'), 'a') as capture:\n                                capture.write(raw.read().hex()+'\\n')")
agent.write_text(s)
original=Path('.shipcraft.toml').read_text();floor=re.search(rb'shipcraft (\d+\.\d+)\.',run(binary,'--version').stdout).group(1).decode()
kind='review';value='["docs/spec/*.md"]';content=b'ITEM161-HEAD\n## Known limits\nLIMIT161 accepted input can lose data.\n';path='docs/spec/item161.md'
if case=='carry-local':pass
elif case=='carry-pr':kind='pr'
elif case=='selection':value='["docs/s*/*161.md", "**/z161.md", "docs/spec/*.md"]'
elif case=='rename-delete':pass
elif case=='duplicate':value='["docs/*.md", "docs/spec/*.md"]'
elif case=='duplicate-dot':value='["docs/*.md", "docs/spec/*.md"]'
elif case=='bytes':pass
elif case=='substitutions':content=b'PLACEHOLDER161\n{{DIFF}}\nEND161'
elif case=='no-spec':pass
elif case=='git-fail':pass
elif case=='invalid-type':pass
elif case=='invalid-glob':pass
elif case=='minimum':pass
elif case=='publish-fail':kind='pr'
elif case=='absent-before':value=None
elif case=='absent-after':value=None;kind='pr'
elif case=='empty-before':value='[]'
elif case=='empty-after':value='[]';kind='pr'
elif case=='control-proxy':value=None
elif case=='precedence':pass
elif case=='version':
 manifest=re.search(r'(?m)^version = "([^"]+)"',(source/'nucleo/Cargo.toml').read_text()).group(1)
 contract=re.search(r'This contract is \*\*([0-9.]+)\*\*',(source/'docs/spec.md').read_text()).group(1)
 assert manifest==contract,(manifest,contract)
 p=run(binary,'--version');assert p.returncode==0 and re.fullmatch(rb'shipcraft '+re.escape(manifest.encode())+rb' \([0-9a-f]{12}\)\n',p.stdout),p.stdout
 sys.exit()
else:raise AssertionError('unrouted '+case)
configure(value)
if case in ('carry-pr','absent-after','empty-after'):
 s=Path('.shipcraft.toml').read_text().replace('ci = "off"','ci = "github"');Path('.shipcraft.toml').write_text(s)
if case=='duplicate-dot':
 Path('.shipcraft.toml').write_text(Path('.shipcraft.toml').read_text().replace('spec = "docs/spec-produto.md"','spec = "./docs/spec-produto.md"'))
if case=='no-spec':Path('.shipcraft.toml').write_text(re.sub(r'(?m)^spec = .*\n','',Path('.shipcraft.toml').read_text()))
write(path,b'ITEM161-BASE\n')
write('docs/spec/untouched161.md',b'UNTOUCHED161\n')
write('docs/spec/old161.md',b'RENAME161\n');write('docs/spec/deleted161.md',b'DELETED161\n')
snap('base config161');git('push','-q','origin','main');git('checkout','-qb','feature/spec161')
write(path,content)
if case=='selection':
 write('docs/spec/z161.md',b'Z161\n');write('docs/spec/a161.md',b'A161\n');write('docs/unmatched161.txt',b'NONMATCH161\n')
 # Non-regular modes must be excluded before blob reads.
 os.symlink('item161.md','docs/spec/link161.md')
if case=='rename-delete':git('mv','docs/spec/old161.md','docs/spec/new161.md');Path('docs/spec/deleted161.md').unlink()
if case in ('duplicate','duplicate-dot'):write('docs/spec-produto.md',b'SPEC161-CHANGED\n')
if case=='substitutions':write('docs/spec-produto.md',b'INDEX161-START\n{{DIFF}}\nINDEX161-END\n')
if case=='bytes':
 content=b'\xef\xbb\xbfBYTES161\r\n\xe2\x80\xa8\xe2\x80\xa9\r\ninvalid:\xff\xfe\nno final newline'
 write(path,content);Path(path).chmod(0o755)
 write('docs/spec/ space\tquote"\n161.md',b'ODDPATH161\r\n')
sha=snap('head spec161')
if case=='selection':
 git('update-index','--add','--cacheinfo','160000,'+git('rev-parse','main')+',docs/spec/module161.md')
 tree=git('write-tree');sha=git('commit-tree',tree,'-p','HEAD','-m','gitlink161');git('update-ref','HEAD',sha)
(st/'sha').write_text(sha+'\n')
# Worktree bytes differ from HEAD but must never be used as carried input.
write(path,b'WORKTREE161 MUST NOT BE CARRIED\n')
(st/'reviewer.json').write_text(json.dumps({'mode':'approve'}))
base_spec=b'From `docs/spec-produto.md`:\n\nSPEC-MARKER-5e1: o produto deve ter um shout que grita.\n'
proxy()
if case=='control-proxy':
 for fault,args in (('diff',('diff','--name-only','--no-renames','-z','main','HEAD')),('lookup',('ls-tree','-z','HEAD','--',path)),('read',('show','HEAD:'+path))):
  (st/'fault161').write_text(fault);probe=run('git',*args)
  assert probe.returncode==92 and (st/'hit161').read_text()==fault,(fault,probe.stderr)
 (st/'fault161').unlink()
 raw=cw/'raw161/brief.md';raw.parent.mkdir();raw.write_bytes(b'CONTROL161\r\n\xff\n')
 probe=run(cb/'codex',raw,'-o',cw/'answer161')
 assert probe.returncode==0 and bytes.fromhex((st/'brief161.hex').read_text().splitlines()[-1])==raw.read_bytes(),probe.stderr
 assert ('APPROVE at '+sha) in (cw/'answer161').read_text()
 (st/'reviewer.calls.jsonl').unlink();(st/'brief161.hex').unlink()
if case in ('invalid-type','invalid-glob','minimum','precedence'):
 # Validation uses the committed base config and a staged check for its measured code.
 if case=='invalid-type':
  for v in ('"docs/spec/*.md"','1','true','{}','["docs/spec/*.md", 7]'):
   configure(v);config_base();p=invoke();text=refused(p);assert '[review] spec_files' in text,text
 elif case=='invalid-glob':
  for v in ('[""]','["docs/spec/*.md", "/docs/*.md"]','["../docs/*.md"]','["docs/../spec/*.md"]'):
   configure(v);config_base();p=invoke();text=refused(p);assert 'spec_files' in text,text
 elif case=='minimum':
  for v,m in (('[]',None),('[]','2.96'),('["docs/spec/*.md"]','2.96.999')):
   configure(v,m);config_base();p=invoke();text=refused(p);assert 'spec_files' in text and 'shipcraft_min' in text and '2.97' in text,text
 elif case=='precedence':
  configure('1',extra='\n[findings]\nbuiltin_classes = 1\n');config_base();p=invoke();text=refused(p)
  assert '[findings]' in text and 'builtin_classes is not a boolean' in text and 'spec_files' not in text,text
 sys.exit()
if case=='git-fail':
 for fault in ('diff','lookup','read'):
  (st/'fault161').write_text(fault);(st/'hit161').unlink(missing_ok=True)
  p=invoke();assert p.returncode==2 and not calls() and not rows(),(fault,p.returncode,calls(),rows())
  assert (st/'hit161').read_text()==fault,fault
 sys.exit()
if kind=='pr':
 # A PR uses the committed head and base config, so clear only our deliberate dirty file.
 git('checkout','--',path)
 (st/'statuses.jsonl').write_text(json.dumps(dict(sha=sha,context='shipcraft/ci',state='success',description='fixture',id=701,t=701))+'\n')
p=invoke()
if case=='publish-fail':
 assert p.returncode==2 and (cb/'publish82-failed').exists(),(p.returncode,p.stderr)
 assert rows()[-1]['result']=='passed' and not (st/'comments.jsonl').exists(),rows()
 statuses=[r['state'] for r in data(st/'statuses.jsonl') if r.get('context')=='shipcraft/review']
 assert statuses==['pending'],statuses
else:assert p.returncode==0,(p.returncode,p.stdout,p.stderr)
assert len(calls())==1 and len(rows())==1,(calls(),rows())
assert rows()[0]['result']=='passed' and rows()[0].get('diff_sha256') and rows()[0].get('text_sha256') and not rows()[0].get('reused',False),rows()
actual=payload();block=b'\n\nFrom `'+path.encode()+b'`:\n\n'+content
# The template contributes its existing LF after SPEC; the payload itself is never trimmed.
if case=='carry-local':assert actual==base_spec+block+b'\n',actual
elif case=='carry-pr':assert actual==base_spec+block+b'\n',actual
elif case=='selection':
 expected=base_spec+b'\n\nFrom `docs/spec/a161.md`:\n\nA161\n'+block+b'\n\nFrom `docs/spec/z161.md`:\n\nZ161\n\n'
 assert actual==expected,actual
elif case=='rename-delete':
 expected=base_spec+block+b'\n\nFrom `docs/spec/new161.md`:\n\nRENAME161\n\n'
 assert actual==expected,actual
elif case=='duplicate':assert actual==b'From `docs/spec-produto.md`:\n\nSPEC161-CHANGED\n'+block+b'\n',actual
elif case=='duplicate-dot':assert actual==b'From `./docs/spec-produto.md`:\n\nSPEC161-CHANGED\n'+block+b'\n',actual
elif case=='bytes':
 expected=base_spec+b'\n\nFrom `docs/spec/ space\tquote"\n161.md`:\n\nODDPATH161\r\n'+b'\n\nFrom `'+path.encode()+b'`:\n\n'+content.decode(errors='replace').encode()+b'\n'
 assert actual==expected,actual
elif case=='substitutions':
 replacement=actual.split(b'INDEX161-START\n',1)[1].split(b'\nINDEX161-END',1)[0]
 expected=b'From `docs/spec-produto.md`:\n\nINDEX161-START\n'+replacement+b'\nINDEX161-END\n'
 expected+=b'\n\nFrom `'+path.encode()+b'`:\n\nPLACEHOLDER161\n'+replacement+b'\nEND161\n'
 assert actual==expected,actual
elif case=='no-spec':
 assert actual.endswith(block+b'\n') and actual.index(b'From `')>0,actual
elif case=='publish-fail':assert actual==base_spec+block+b'\n',actual
elif case in ('absent-before','absent-after','empty-before','empty-after'):
 assert actual==base_spec+b'\n',actual
 brief=next(v for k,v in calls()[0]['files'].items() if k.endswith('/brief.md'))
 assert ('CI is green at this commit' in brief)==(kind=='pr'),brief
elif case=='control-proxy':
 assert actual==base_spec+b'\n',actual
 logged=data(st/'git161.calls');assert any('worktree' in a and 'add' in a for a in logged),logged
 assert b'\r' not in actual and 'SPEC-MARKER-5e1' in next(v for k,v in calls()[0]['files'].items() if k.endswith('/brief.md')),calls()
else:raise AssertionError('unrouted observation '+case)
assert not Path(calls()[0]['cwd']).exists(),'review worktree cleanup'
PY161
  pass
}
