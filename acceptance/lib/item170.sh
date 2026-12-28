# Item 170: RED file cases through the public CLI and JUnit.
item170_langs() { echo core node; }
item170_cases() {
  local c
  if [ -z "${l:-}" ] || [ "$l" = node ]; then
    for c in real-missing real-top real-old real-dynamic; do echo "v1-170.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = core ]; then
    for c in mixed all project-name prefix repeated other-suite not-a-tail not-a-file \
      redo redo-held replace order error-wins log-fails docs; do echo "v1-170.$c"; done
  fi
}
item170_case() {
  EXPECT="item 170: ${CASE#v1-170.}"
  v1_start
  must_accept 'file-case RED contract' cmd "$PY" - "${CASE#v1-170.}" "$(command -v shipcraft)" "$CW" "$ACEITE" <<'PY170'
import json
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path
from xml.sax.saxutils import quoteattr

case, binary, work, acceptance = sys.argv[1:]
binary = str(Path(binary).resolve())
work, acceptance = Path(work).resolve(), Path(acceptance).resolve()
project = work / 'project170'
project.mkdir()
os.chdir(project)

def write(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding='utf-8')

def run(*args, timeout=120):
    result = subprocess.run(args, capture_output=True, timeout=timeout)
    print(f'$ {args!r} [exit {result.returncode}]\n'
          f'--- stdout ---\n{result.stdout.decode(errors="replace")}'
          f'--- stderr ---\n{result.stderr.decode(errors="replace")}', flush=True)
    return result

def ok(*args, timeout=120):
    result = run(*args, timeout=timeout)
    assert result.returncode == 0, (args, result.returncode)
    return result.stdout.decode().strip()

def git(*args):
    return ok('git', *args)

def commit(message):
    git('add', '-A')
    git('commit', '-qm', message)

def repo():
    git('init', '-qb', 'main')
    git('config', 'user.name', 'Item 170 fixture')
    git('config', 'user.email', 'item170@example.invalid')
    write('.gitignore', 'node_modules/\n')

def feature():
    base = git('rev-parse', 'HEAD')
    git('update-ref', 'refs/remotes/origin/main', base)
    git('symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/main')
    git('checkout', '-qb', 'feature/item170')

def real_fixture(old_source=None):
    repo()
    write('package.json', '{"name":"item170","private":true,"type":"module"}\n')
    ok('npm', 'install', '--save-dev', '--no-audit', '--no-fund', '--loglevel=error', 'vitest@2.1.9',
       timeout=int(os.environ.get('SHIPCRAFT_ACCEPTANCE_NET_TIMEOUT', '600')))
    write('vitest.config.js', 'export default { test: { minWorkers: 1, maxWorkers: 1 } };\n')
    write('test/base.test.js', 'import {test} from "vitest"; test("base170", () => {});\n')
    if old_source is not None:
        write(old, old_source)
    commit('chore: install Vitest fixture')
    ok(binary, 'init', '--lang', 'node')
    config = Path('.shipcraft.toml').read_text()
    assert 'vitest run' in config and not re.search(r'^check\s*=', config, re.M), config
    commit('chore: install Shipcraft')
    feature()

def rows():
    path = Path('.git/shipcraft/runs.jsonl')
    return [json.loads(line) for line in path.read_text().splitlines()] if path.is_file() else []

def red(*args, measured=True):
    before = len(rows())
    result = run(binary, 'red', *args)
    if not measured:
        return result, {}
    [row] = rows()[before:]
    assert row['layer'] == 'red', row
    return result, row

def locks():
    return {p: p.read_bytes() for p in Path('.shipcraft/locks').glob('*.json')}

def contract():
    [path] = locks()
    return path, json.loads(path.read_bytes())

def refusal(result, row, names, stub, retry, suffix=''):
    reason = 'the suite failed outside any test in: ' + names
    why = ('vitest reports a test file as a case only while the file fails outside its tests '
           '(an import, a syntax error, no test, a hook or an assertion at its top level), '
           'so a lock on it could never close')
    next_step = ("read the file's error in the suite's output and fix its cause: for a missing module, "
                 f'{stub}; move an assertion or a hook at the file\'s top level into a test; '
                 f'rename a test that has its file\'s path as its name; {retry}{suffix}')
    expected = f'shipcraft refused: {reason}\nWhy: {why}\nNext: {next_step}\n'.encode()
    marker = b'shipcraft refused:'
    offset = result.stderr.find(marker)
    stderr = result.stderr[offset:] if offset >= 0 else b''
    stdout_clean = marker not in result.stdout and not set(expected.splitlines()) & set(result.stdout.splitlines())
    observed_row = tuple(row.get(key) for key in ('result', 'code', 'reason'))
    expected_row = ('refused', 'file-failed', reason) if row else (None, None, None)
    return ((result.returncode, stderr, stdout_clean, observed_row),
            (1, expected, True, expected_row))

def junit(*groups):
    return '<testsuites>' + ''.join(
        f'<testsuite name={quoteattr(parent)}>{body}</testsuite>' for parent, body in groups
    ) + '</testsuites>'

def testcase(classname, name, outcome='<failure type="AssertionError"/>', file=None):
    location = '' if file is None else f' file={quoteattr(file)}'
    return f'<testcase classname={quoteattr(classname)} name={quoteattr(name)}{location}>{outcome}</testcase>'

def canned(*, suites=(), globs=('test/*.case',), baseline=()):
    repo()
    command = shlex.join([sys.executable, str(project / 'runner170.py'), '{junit}'])
    script = r'''import os
import sys
from pathlib import Path

with Path(TRACE).open('a') as log:
    print(os.environ.get('SHIPCRAFT_STEP'), file=log)
Path(sys.argv[1]).write_bytes(Path('report170.xml').read_bytes())
print('canned item170 report written', flush=True)
'''
    write('runner170.py', script.replace('TRACE', repr(str(work / 'steps170'))))
    for path in baseline:
        write(path, 'fixture already on the base\n')
    commit('chore: prepare canned JUnit fixture')
    ok(binary, 'init', '--lang', 'other', '--command', command, '--glob', globs[0])
    config = 'shipcraft_min = "0.0"\nlang = "python"\nrunner = "pytest"\n'
    if not suites:
        config += f'test_command = {json.dumps(command)}\ntest_globs = {json.dumps(globs)}\nfilter = "command"\n'
    for name, root in suites:
        Path(root).mkdir(parents=True, exist_ok=True)
        config += (f'\n[[suite]]\nname = {json.dumps(name)}\nroot = {json.dumps(root)}\n'
                   f'command = {json.dumps(command)}\nglobs = {json.dumps(globs)}\nfilter = "command"\n')
    write('.shipcraft.toml', config)
    commit('chore: configure the canned JUnit suite')
    feature()

def report(*groups, root='.'):
    write(Path(root) / 'report170.xml', junit(*groups))

def existing_lock(parent, *, hold_file_case):
    write(file_case, 'the original locked bytes\n')
    name = file_case if hold_file_case else 'still-here'
    report((parent, testcase(file_case, name)))
    ok(binary, 'red')
    path, lock = contract()
    assert lock['failing_at_red'] == [f'{file_case}::{name}'], lock
    commit('test: original RED')
    assert json.loads(path.read_bytes())['state'] == 'open'
    return path


node_stub = 'create the stub: export the function with the right signature and body `throw new Error("not implemented")`'
python_stub = 'create the stub: the function exists and raises `NotImplementedError`'
ordinary = 'then run `shipcraft red` again'
replace_retry = 'then run `shipcraft red --replace --reason "<why>"` again'
old = 'test/old.test.js'
file_case = 'test/broken.case'
neu = 'test/neu.test.js'

if case == 'real-missing':
    real_fixture()
    write(neu, 'import {test, expect} from "vitest";\nimport {value} from "../value.js";\n'
               'test("neu", () => expect(value()).toBe(1));\n')
    result, row = red()
    assert (row['selection'], row['selected_files'], row['fallback']) == ('changed', 1, None), row
    if result.returncode == 0:
        _, lock = contract()
        assert lock['failing_at_red'] == [f'{neu}::{neu}'], lock
    actual, expected = refusal(result, row, f'{neu}::{neu}', node_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks(), locks()
    write('value.js', 'export function value() { throw new Error("not implemented"); }\n')
    ok(binary, 'red')
    path, lock = contract()
    assert lock['failing_at_red'] == [f'{neu}::neu'], lock
    commit('test: RED with a stub')
    assert json.loads(path.read_bytes())['state'] == 'open'
    write('value.js', 'export function value() { return 1; }\n')
    commit('feat: implement value')
    assert json.loads(path.read_bytes())['state'] == 'closed'
elif case == 'real-top':
    real_fixture()
    write('test/z-empty.test.js', 'export const unused = true;\n')
    write('test/c-after.test.js', 'import {afterAll, expect, test} from "vitest";\n'
          'afterAll(() => { throw new Error("after170"); });\n'
          'test("also failed", () => expect(1).toBe(2));\n')
    write('test/b-before.test.js', 'import {beforeAll, test} from "vitest";\n'
          'beforeAll(() => { throw new Error("before170"); });\n'
          'test("skipped by beforeAll", () => {});\n')
    write('test/a-assert.test.js', 'import {expect, test} from "vitest";\n'
          'expect(1).toBe(2);\ntest("never collected", () => {});\n')
    result, row = red()
    names = ('test/a-assert.test.js::test/a-assert.test.js, '
             'test/b-before.test.js::test/b-before.test.js, '
             'test/c-after.test.js::test/c-after.test.js and 1 more')
    actual, expected = refusal(result, row, names, node_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks(), locks()

elif case == 'real-old':
    real_fixture(old_source='import "../missing-old170.js";\n')
    write(neu, 'import {test, expect} from "vitest";\n'
               'test("own failure", () => expect(1).toBe(2));\n'
               'test("own control", () => expect(1).toBe(1));\n')
    with Path('.shipcraft.toml').open('a') as config:
        config.write('\n# Use the full run with the old file still in scope.\n')
    result, row = red()
    assert result.returncode == 0 and row['selection'] == 'all', row
    _, lock = contract()
    assert lock['failing_at_red'] == [f'{neu}::own failure'], lock
    assert f'{old}::{old}' not in lock['cases'] and old in lock['files'], lock
    assert lock['controls'] == [f'{neu}::own control'], lock
    notice = f'shipcraft: not locked, failing in test files this RED did not change: {old}::{old}; CI runs them\n'
    assert notice.encode() in result.stdout and notice.encode() not in result.stderr

elif case == 'real-dynamic':
    real_fixture()
    write(neu, 'import {test} from "vitest";\n'
               'test("dynamic import170", async () => { await import("../missing-dynamic170.js"); });\n')
    result, row = red()
    assert result.returncode == 0 and row['selection'] == 'changed', row
    _, lock = contract()
    assert lock['cases'] == lock['failing_at_red'] == [f'{neu}::dynamic import170'], lock
    assert b'missing-dynamic170.js' in result.stderr

elif case == 'mixed':
    canned()
    write(file_case, 'changed file case\n')
    write('test/own.case', 'changed real test\n')
    report(('test/own.case', testcase('test/own.case', 'own failure')),
           (file_case, testcase(file_case, file_case, '<failure/>')))
    result, row = red()
    assert (row['selection'], row['selected_files'], row['fallback']) == ('changed', 2, None), row
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub, ordinary)
    steps = (work / 'steps170').read_text().splitlines()
    assert (actual, steps) == (expected, ['red-narrowed']), (actual, expected, steps)
    assert not locks(), locks()
    assert b'canned item170 report written' in Path('.git/shipcraft/output/red.log').read_bytes()
    assert not any(text in result.stdout for text in
                   (b'shipcraft: not locked,', b'shipcraft: controls:')), result.stdout
    assert not Path('.git/shipcraft/tmp').exists()

elif case == 'all':
    canned(baseline=(file_case,))
    write('test/own.case', 'changed real test\n')
    report((file_case, testcase(file_case, file_case)),
           ('test/own.case', testcase('test/own.case', 'own failure')))
    result, row = red('--all')
    assert (row['selection'], row['fallback']) == ('all', '--all'), row
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub, ordinary,
                               '; without --all, red leaves out the files this RED did not change')
    assert actual == expected, (actual, expected)
    assert not locks(), locks()

elif case == 'project-name':
    canned(globs=('**/*.case',))
    classname = 'packages/api/test/neu.case'
    write(classname, 'project-relative name\n')
    report((classname, testcase(classname, 'test/neu.case', '<failure type="SyntaxError"/>')))
    result, row = red()
    actual, expected = refusal(result, row, f'{classname}::test/neu.case', python_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks(), locks()

elif case == 'prefix':
    canned(suites=(('zeta', 'packages/z'), ('alpha\tgroup', 'packages/a')))
    write('packages/z/test/last.case', 'suite-local classname\n')
    write('packages/a/test/a & é.case', 'decoded classname and testcase name\n')
    report(('test/last.case', testcase('test/last.case', 'test/last.case')), root='packages/z')
    report(('test/a & é.case', testcase('test/a & é.case', 'test/a & é.case')), root='packages/a')
    result, row = red()
    names = r'alpha\tgroup:test/a & é.case::test/a & é.case, zeta:test/last.case::test/last.case'
    actual, expected = refusal(result, row, names, python_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks(), locks()

elif case == 'repeated':
    canned()
    write(file_case, 'duplicate report id\n')
    report((file_case, testcase(file_case, file_case)),
           (file_case, testcase(file_case, file_case, '')))
    result, row = red()
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks(), locks()

elif case == 'other-suite':
    canned()
    path = existing_lock('different parent', hold_file_case=True)
    assert json.loads(path.read_bytes())['cases'] == [f'{file_case}::{file_case}']

elif case == 'not-a-tail':
    canned()
    write(file_case, 'name begins inside a path component\n')
    report((file_case, testcase(file_case, 'roken.case')))
    result, row = red()
    assert result.returncode == 0 and row['result'] == 'passed', row
    _, lock = contract()
    assert lock['cases'] == lock['failing_at_red'] == [f'{file_case}::roken.case'], lock

elif case == 'not-a-file':
    canned()
    write('test/adder.case', 'a real path, unlike the class and suite name\n')
    report(('adder', testcase('adder', 'adder', file='test/adder.case')))
    result, row = red()
    assert result.returncode == 0 and row['result'] == 'passed', row
    _, lock = contract()
    assert lock['cases'] == lock['failing_at_red'] == ['adder::adder'], lock
    assert 'test/adder.case' in lock['files'] and 'adder' not in lock['files'], lock

elif case == 'redo':
    canned()
    existing_lock(file_case, hold_file_case=False)
    before = locks()
    write(file_case, 'the original file now fails to load\n')
    write('test/second.case', 'second file reports the old test id\n')
    report((file_case, testcase(file_case, file_case)),
           ('test/second.case', testcase(file_case, 'still-here', file='test/second.case')))
    result, row = red('--redo')
    assert row['redo'] is True, row
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub,
                               'then run `shipcraft red --redo` again')
    assert actual == expected, (actual, expected)
    assert locks() == before, locks()

elif case == 'redo-held':
    canned()
    existing_lock('legacy reporter parent', hold_file_case=True)
    before = locks()
    # The held identity sorts fourth. It must affect the advice even when cut.
    earlier = ['test/aa.case', 'test/ab.case', 'test/ac.case']
    for name in earlier:
        write(name, 'additional broken file\n')
    report(*((name, testcase(name, name)) for name in [file_case, *earlier]))
    result, row = red('--redo')
    assert row['redo'] is True, row
    names = 'test/aa.case::test/aa.case, test/ab.case::test/ab.case, test/ac.case::test/ac.case and 1 more'
    retry = ('then run `shipcraft red --replace --reason "<why>"`, or, if a commit after the RED '
             'changed more than Markdown, open the new RED on a new branch from the base')
    actual, expected = refusal(result, row, names, python_stub, retry)
    assert actual == expected, (actual, expected)
    assert locks() == before, locks()

elif case == 'replace':
    canned()
    path = existing_lock('legacy reporter parent', hold_file_case=True)
    before = locks()
    report((file_case, testcase(file_case, file_case)))
    args = ('--replace', '--reason', 'make the module load')
    result, row = red(*args)
    assert row['replace'] is True, row
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub, replace_retry)
    assert actual == expected, (actual, expected)
    assert locks() == before, locks()
    write('value.py', 'def value():\n    raise NotImplementedError\n')
    report((file_case, testcase(file_case, 'now runs')))
    ok(binary, 'red', *args)
    repaired = locks()
    assert json.loads(repaired.pop(path))['state'] == 'abandoned'
    [lock] = map(json.loads, repaired.values())
    assert (lock['state'], lock['failing_at_red']) == ('open', [f'{file_case}::now runs']), lock

elif case == 'order':
    canned(suites=(('healthy', 'matching'), ('missing', 'no-match')), baseline=('matching/test/broken.case',))
    # A file case eligible for locking in one suite must not hide the other suite's empty glob.
    report((file_case, testcase(file_case, file_case)), root='matching')
    report(('empty', testcase('empty', 'failure in empty-glob suite')), root='no-match')
    result, row = red('--all')
    assert (result.returncode, row['code']) == (1, 'suite-without-tests'), row
    assert b'canned item170 report written' in result.stderr
    assert any(b'no-match' in line for line in result.stderr.splitlines() if line.startswith(b'shipcraft refused:'))
    assert not locks(), locks()

elif case == 'error-wins':
    canned()
    write(file_case, 'failure and error with the same id\n')
    report((file_case, testcase(file_case, file_case)),
           (file_case, testcase(file_case, file_case, '<error message="collection170"/>')))
    result, row = red()
    assert (result.returncode, row['code']) == (1, 'error-before-assertions'), row
    headline = f'shipcraft refused: the suite errored before assertions in: {file_case}::{file_case}\n'
    assert headline.encode() in result.stderr and not locks(), (result.stderr, locks())

elif case == 'log-fails':
    canned()
    write(file_case, 'failure before the log append\n')
    report((file_case, testcase(file_case, file_case)))
    log = Path('.git/shipcraft/runs.jsonl')
    log.unlink()
    log.mkdir()
    result, row = red(measured=False)
    actual, expected = refusal(result, row, f'{file_case}::{file_case}', python_stub, ordinary)
    assert actual == expected, (actual, expected)
    assert not locks() and log.is_dir()

elif case == 'docs':
    spec = (acceptance.parent / 'docs/spec.md').read_text()
    links = re.findall(r'\]\(spec/(item-\d+\.md)\)', spec)
    commands = next(line for line in spec.splitlines() if line.startswith('| `red ['))
    code = next(line for line in spec.splitlines() if line.startswith('| `file-failed` |'))
    assert links[links.index('item-52.md') + 1] == 'item-170.md', links
    assert '`group-failed`, `file-failed` (item 170)' in commands, commands
    assert 'failed outside its tests' in code and 'item 170' in code, code
    section = spec.split('## 11. Versioning', 1)[1]
    version = ok(binary, '--version').split()[1]
    manifest = (acceptance.parent / 'nucleo/Cargo.toml').read_text()
    assert re.findall(r'This contract is \*\*([\d.]+)\*\*', section) == [version], version
    assert re.findall(r'^version = "([\d.]+)"$', manifest, re.M) == [version], version
    assert tuple(map(int, version.split('.'))) >= (2, 104, 0), version

else:
    raise AssertionError(f'unrouted item 170 case: {case}')
PY170
  pass
}
