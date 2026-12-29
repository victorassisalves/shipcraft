# Item 171: committed test files and empty JUnit reports through public CI.
item171_langs() { echo core python node go; }
item171_cases() {
  local c
  if [ -z "${l:-}" ] || [ "$l" = python ]; then
    for c in real-pytest real-init-python; do echo "v1-171.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = node ]; then
    for c in real-vitest real-init-node; do echo "v1-171.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = go ]; then
    for c in real-go real-init-go; do echo "v1-171.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = core ]; then
    for c in suites first-file overlap overlap-both skipped names red-first open \
      config-change config-globs config-removed config-comment config-uncommitted config-stale \
      first-install dirty pr pr-summary-error pr-control log-fails docs; do echo "v1-171.$c"; done
  fi
}
item171_case() {
  EXPECT="item 171: ${CASE#v1-171.}"
  v1_start codex
  must_accept 'empty JUnit CI contract' cmd "$PY" - "${CASE#v1-171.}" "$(command -v shipcraft)" "$CW" "$CB" "$ACEITE" <<'PY171'
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

case, binary, work, tools, acceptance = sys.argv[1:]
work, tools, acceptance = (Path(p).resolve() for p in (work, tools, acceptance))
config_file = Path('.shipcraft.toml')
log = Path('.git/shipcraft/runs.jsonl')
state = tools / 'state'
branch = 'feature/item171'

def equal(label, actual, expected):
    assert actual == expected, (label, actual, expected)

def write(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding='utf-8')

def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=120)
    print(f'$ {shlex.join(args)} [exit {result.returncode}]\n'
          f'--- stdout ---\n{result.stdout.decode(errors="replace")}'
          f'--- stderr ---\n{result.stderr.decode(errors="replace")}', flush=True)
    return result

def ok(*args):
    result = run(*args)
    equal(shlex.join(args), result.returncode, 0)
    return result.stdout.decode().strip()

def git(*args):
    return ok('git', *args)

def commit(message):
    git('add', '-A')
    git('commit', '-qm', message)
    return git('rev-parse', 'HEAD')

def feature(content='item171 feature\n'):
    write('feature.txt', content)
    return commit('chore: fixture feature')

def history(config, *, first=False, publish=False):
    if not first:
        write(config_file, config)
        commit('chore: configure fixture')
    base = git('rev-parse', 'HEAD')
    if publish:
        origin = str(tools / 'origin.git')
        git('init', '-q', '--bare', '-b', 'main', origin)
        write(state / 'origin', origin + '\n')
        git('remote', 'add', 'origin', origin)
        git('push', '-q', 'origin', 'main')
        git('remote', 'set-head', 'origin', 'main')
    git('checkout', '-qb', branch)
    if first:
        write(config_file, config)
    feature()
    return base

def records(path):
    return [json.loads(line) for line in path.read_text().splitlines()] if path.is_file() else []

def ci(base):
    before = len(records(log))
    result = run(binary, 'ci', '--base', base)
    [row] = records(log)[before:]
    equal('measurement layer', row['layer'], 'ci')
    return result, row

def header(lang='python', runner='pytest'):
    return f'shipcraft_min = "0.0"\nlang = "{lang}"\nrunner = "{runner}"\n'

def top(command, globs):
    return f'test_command = {json.dumps(command)}\ntest_globs = {json.dumps(globs)}\n'

def suite(name, root, command, globs):
    label = '' if name is None else f'name = {json.dumps(name, ensure_ascii=False)}\n'
    return ('\n[[suite]]\n' + label + f'root = {json.dumps(root)}\n'
            f'command = {json.dumps(command)}\nglobs = {json.dumps(globs)}\n'
            'filter = "command"\n')

# Record the report from the actual invocation before Shipcraft removes it.
audit = str(work / 'audit171.py')
write(audit, '''import json, subprocess, sys
import xml.etree.ElementTree as ET
from pathlib import Path

args = sys.argv[1:]
status = subprocess.call(args)
for index, arg in enumerate(args):
    if arg in ('--junitfile', '--junitxml', '--outputFile.junit'):
        path = Path(args[index + 1])
    elif arg.startswith(('--junitfile=', '--junitxml=', '--outputFile.junit=')):
        path = Path(arg.split('=', 1)[1])
    else:
        continue
    if path.is_file():
        cases = [(case.get('name'), [child.tag for child in case])
                 for case in ET.parse(path).iter('testcase')]
        name = Path(args[0]).name.removesuffix('.real171')
        print('audit171 ' + json.dumps([name, status, cases]), flush=True)
    break
sys.exit(status)
''')

def audited(*args):
    return shlex.join([sys.executable, audit, *args])

def audits(result):
    return [json.loads(line.removeprefix(b'audit171 ')) for line in result.stderr.splitlines()
            if line.startswith(b'audit171 ')]

def audit_init_tool(command):
    name = shlex.split(command)[0]
    if '/' in name:
        shim = Path(name)
        original = shim.with_name(shim.name + '.real171')
        shim.rename(original)
        executable = str(original)
    else:
        shim = tools / name
        executable = shutil.which(name)
        assert executable, name
    write(shim, f'#!/bin/sh\nexec {audited(executable)} "$@"\n')
    shim.chmod(0o755)

empty = '<testsuites><testsuite name="empty171" tests="0"/></testsuites>'
passed = '<testcase classname="item171" name="ran171"/>'
skipped = '<testcase classname="item171" name="skipped171"><skipped/></testcase>'
failed = '<testcase classname="item171" name="failed171"><failure type="AssertionError"/></testcase>'

def junit(body):
    return f'<testsuites><testsuite><testsuite>{body}</testsuite></testsuite></testsuites>'

def report(root, xml, name='report171.xml'):
    write(Path(root) / name, xml)

def canned_command(root='.', source='report171.xml'):
    return shlex.join([sys.executable, os.path.relpath('runner171.py', root), source, '{junit}'])

def canned(suites=(), *, globs=('**',), local=False, xml=empty):
    # Keep all runner inputs relative so CI on a copy must read the copy.
    Path('tests/test_smoke.py').unlink()
    write('runner171.py', '''import json, sys
import xml.etree.ElementTree as ET
from pathlib import Path
source, target = map(Path, sys.argv[1:])
data = source.read_text()
if '<ANCHOR/>' in data:
    data = data.replace('<ANCHOR/>', Path('test_anchor.py').read_text().strip())
target.write_text(data)
cases = [[case.get('name'), [child.tag for child in case]]
         for case in ET.parse(target).iter('testcase')]
print('canned171 ' + json.dumps([Path.cwd().name, source.name, cases]), flush=True)
''')
    config = header()
    if not suites:
        report('.', xml)
        config += top(canned_command(), list(globs)) + 'filter = "command"\n'
    if local:
        config += '[execution]\nci = "local"\nreview = "local"\n'
    for name, root, suite_globs, body in suites:
        report(root, body)
        config += suite(name, root, canned_command(root), suite_globs)
    return config

def reports(result):
    return [json.loads(line.removeprefix(b'canned171 ')) for line in result.stderr.splitlines()
            if line.startswith(b'canned171 ')]

def remove_smoke(path):
    Path(path).unlink()
    commit('chore: prepare project without tests')

def init_ci(lang):
    ok(binary, 'init', '--lang', lang)
    config = tomllib.loads(config_file.read_text())
    base = commit('chore: install Shipcraft')
    feature()
    audit_init_tool(config['test_command'])
    result, row = ci('HEAD~1')
    assert base[:7].encode() in result.stdout, result.stdout
    return config, result, row

ok_line = b'shipcraft: CI ok.\n'
ownership = b'shipcraft: ci publishes no status; shipcraft pr runs CI and publishes shipcraft/ci on HEAD.\n'
warning_prefix = b'shipcraft: warning: '
base_note = '; a change to this suite in .shipcraft.toml can go in this range'
copy_note = '; CI judged a copy of HEAD, without your uncommitted files'
top_keys = '`test_command`'
top_globs = '`test_globs`'
suite_keys = '`root` or `command`'
suite_globs = 'its `globs`'

def headline(count, entries):
    return f'{count} suite(s) have test files and reported no test at HEAD: {entries}'

def refusal(result, row, reason, keys, globs, suffix, *, child=False):
    why = ('the runner found, selected or built none of those files, or a later run in the same '
           'command overwrote the report, so nothing shows they were tested')
    next_step = ("run the suite's command in its root and see why it reports no test: the runner's "
                 "own config (vitest's include, pytest's testpaths, python_files or markers, Go's "
                 f'build tags), or {keys} in .shipcraft.toml; if CI should not run those files, '
                 f'narrow {globs} to the files this suite runs{suffix}')
    expected = f'shipcraft refused: {reason}\nWhy: {why}\nNext: {next_step}\n'.encode()
    start = result.stderr.find(b'shipcraft refused:')
    block = result.stderr[start:] if start >= 0 else b''
    if child:
        block = b''.join(block.splitlines(keepends=True)[:3])
    wrong_stream = any(line.startswith((b'shipcraft refused:', b'Why:', b'Next:'))
                       for line in result.stdout.splitlines())
    if row is not None:
        actual_row = (row['result'], row['code'], row.get('reason'), 'failed' in row, 'failed_count' in row)
        expected_row = ('refused', 'suite-empty', reason, False, False)
    else:
        actual_row = expected_row = None
    return (((None if child else result.returncode), block, wrong_stream,
             warning_prefix in result.stdout + result.stderr, actual_row),
            ((None if child else 1), expected, False, False, expected_row))

def success(result, row, warning=None):
    equal('CI exit and measured verdict', (result.returncode, row['result'], row['code']), (0, 'passed', ''))
    expected = (warning or b'') + ok_line + ownership
    assert result.stdout.endswith(expected), (result.stdout, expected)
    equal('warning stream and count',
          (result.stdout.count(warning_prefix), result.stderr.count(warning_prefix)),
          (int(warning is not None), 0))
    assert b'shipcraft refused:' not in result.stdout + result.stderr

def warning_line(reason):
    return (f"shipcraft: warning: {reason}; not refused, since this range changes or removes them "
            "in .shipcraft.toml, which CI judges by the base's\n").encode()

def suite_red(result, row, failure):
    expected = (b'shipcraft refused: the suite fails at HEAD and there is no open cycle\n'
                b'Why: outside an open cycle the suite stays green; a new failing test starts with RED\n'
                b'Next: fix the code, or open the new test cycle with `shipcraft red`\n')
    equal('suite-red precedence, stream and case',
          (result.returncode, result.stderr[result.stderr.find(b'shipcraft refused:'):],
           b'shipcraft refused:' in result.stdout, row['code'], row['failed'], row['failed_count']),
          (1, expected, False, 'suite-red', [failure], 1))

if case == 'real-pytest':
    Path('tests/test_smoke.py').unlink()
    write('tests/test_a.py', 'def test_a171():\n    assert False\n')
    write('ignored/.gitkeep', '')
    write('pytest.ini', '[pytest]\ntestpaths = ignored\n')
    command = audited(shutil.which('pytest'), '-q', '-p', 'no:cacheprovider', '--junitxml={junit}')
    base = history(header() + top(command, ['tests/**/*.py']))
    result, row = ci(base)
    equal('pytest exited 5 and wrote an empty JUnit report', audits(result), [['pytest', 5, []]])
    assert b'no tests ran' in result.stderr
    reason = headline(1, '. (root ., tests/test_a.py)')
    actual, expected = refusal(result, row, reason, top_keys, top_globs, base_note)
    write('pytest.ini', '[pytest]\ntestpaths = tests\n')
    commit('fix: let pytest collect the committed test')
    fixed, fixed_row = ci(base)
    equal('fixed pytest selection', audits(fixed), [['pytest', 1, [['test_a171', ['failure']]]]])
    suite_red(fixed, fixed_row, 'tests.test_a::test_a171')
    assert actual == expected, (actual, expected)

elif case == 'real-vitest':
    Path('src/smoke.test.ts').unlink()
    write('src/a.test.ts', 'import {test, expect} from "vitest"; test("item171", () => expect(0).toBe(1));\n')
    write('vitest.config.ts', 'export default { test: { include: ["elsewhere/**/*.test.ts"] } };\n')
    command = audited(shutil.which('node'), 'node_modules/vitest/vitest.mjs', 'run',
                      '--reporter=default', '--reporter=junit', '--outputFile.junit={junit}')
    result, row = ci(history(header('node', 'vitest') + suite('node171', '.', command, ['src/**/*.test.ts'])))
    equal('Vitest exited 1 and wrote an empty report', audits(result), [['node', 1, []]])
    assert b'No test files found' in result.stderr
    actual, expected = refusal(result, row, headline(1, 'node171 (root ., src/a.test.ts)'),
                               suite_keys, suite_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'real-go':
    Path('smoke_test.go').unlink()
    write('value_test.go', '//go:build item171_integration\n\npackage textutil\n\n'
          'import "testing"\n\nfunc TestValue(t *testing.T) { t.Fatal("item171") }\n')
    command = audited(str(Path(os.environ['GOBIN']) / 'gotestsum'), '--junitfile', '{junit}', '--', '-count=1', './...')
    result, row = ci(history(header('go', 'gotestsum') + top(command, ['**/*_test.go'])))
    equal('gotestsum exited 0 and wrote an empty report', audits(result), [['gotestsum', 0, []]])
    assert b'DONE 0 tests' in result.stderr
    actual, expected = refusal(result, row, headline(1, '. (root ., value_test.go)'),
                               top_keys, top_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'real-init-python':
    remove_smoke('tests/test_smoke.py')
    config, result, row = init_ci('python')
    equal('init pytest actually wrote empty JUnit', [audit[1:] for audit in audits(result)], [[5, []]])
    assert b'no tests ran' in result.stderr
    success(result, row)

elif case == 'real-init-node':
    remove_smoke('src/smoke.test.ts')
    config, result, row = init_ci('node')
    assert 'tsc' in config['check'], config
    equal('init Vitest actually wrote empty JUnit', [audit[1:] for audit in audits(result)], [[1, []]])
    assert b'No test files found' in result.stderr
    success(result, row)

elif case == 'real-init-go':
    os.environ['PATH'] += os.pathsep + os.environ['GOBIN']
    remove_smoke('smoke_test.go')
    config, result, row = init_ci('go')
    assert 'go vet' in config['check'], config
    equal('init gotestsum actually wrote empty JUnit', audits(result), [['gotestsum', 0, []]])
    assert b'DONE 0 tests' in result.stderr
    success(result, row)

elif case == 'suites':
    config = canned([
        ('z\teta', 'path with space', ['**'], empty),
        (None, 'quebec', ['**'], empty),
        ('é\u2029end', 'alpha\u2028beta', ['**'], empty),
        ('bravo', 'bravo', ['**'], empty),
        ('healthy', 'healthy', ['**'], junit(passed)),
    ])
    for root, filename in [('path with space', 'test_a.py'), ('quebec', 'value_test.py'),
                           ('alpha\u2028beta', 'a.spec.cts'), ('bravo', 'a.test.mjs'),
                           ('healthy', 'test_healthy.py')]:
        write(Path(root) / filename, 'test-named fixture\n')
    result, row = ci(history(config))
    equal('one report per configured suite',
          reports(result), [[root, 'report171.xml', cases] for root, cases in
                            [('path with space', []), ('quebec', []), ('alpha\u2028beta', []),
                             ('bravo', []), ('healthy', [['ran171', []]])]])
    entries = (r'z\teta (root path with space, path with space/test_a.py), quebec (root quebec, quebec/value_test.py), '
               r'é\u{2029}end (root alpha\u{2028}beta, alpha\u{2028}beta/a.spec.cts) and 1 more')
    actual, expected = refusal(result, row, headline(4, entries), suite_keys, suite_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'first-file':
    config = canned()
    for path in ('conftest.py', 'jest.config.js', 'testdata/x_test.go', 'a/helpers/test_a.py',
                 'b/fixtures/test_b.py', 'z/test_z.py', 'é/test_a.py', 'x tests/test_b.py'):
        write(path, 'fixture\n')
    write('x tests/test_a\t.py', 'executable tracked test-named file\n')
    Path('x tests/test_a\t.py').chmod(0o755)
    Path('a.test.js').symlink_to('jest.config.js')
    base = history(config)
    write('00.test.ts', 'untracked decoy\n')
    result, row = ci(base)
    equal('empty canned report', [report[2] for report in reports(result)], [[]])
    reason = headline(1, r'. (root ., x tests/test_a\t.py)')
    actual, expected = refusal(result, row, reason, top_keys, top_globs, base_note + copy_note)
    assert actual == expected, (actual, expected)

elif case == 'overlap':
    config = canned([('outer', '.', ['**'], empty), ('inner', 'nested', ['**'], junit(passed))])
    write('nested/a.spec.ts', 'the nested suite answers for this test\n')
    result, row = ci(history(config))
    equal('outer empty and inner ran', reports(result),
          [[Path.cwd().name, 'report171.xml', []], ['nested', 'report171.xml', [['ran171', []]]]])
    success(result, row)

elif case == 'overlap-both':
    config = canned([('outer', '.', ['**'], empty), ('inner', 'nested', ['**'], empty)])
    write('nested/a.spec.ts', 'both suites leave this test out\n')
    result, row = ci(history(config))
    equal('both reports were empty', reports(result),
          [[Path.cwd().name, 'report171.xml', []], ['nested', 'report171.xml', []]])
    entries = 'outer (root ., nested/a.spec.ts), inner (root nested, nested/a.spec.ts)'
    actual, expected = refusal(result, row, headline(2, entries), suite_keys, suite_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'skipped':
    config = canned(xml=junit(skipped))
    write('tests/test_skipped.py', '# one nested skipped testcase in JUnit\n')
    result, row = ci(history(config))
    equal('skipped case at depth', reports(result),
          [[Path.cwd().name, 'report171.xml', [['skipped171', ['skipped']]]]])
    success(result, row)

elif case == 'names':
    config = canned(globs=['**/*.py', '**/*.go', '**/*.js', '**/*.rs', '**/*.ts'])
    for path in ('conftest.py', 'jest.config.js', 'testdata/a_test.go', 'tests/fixtures/test_x.py',
                 'tests/a.rs', 'project/helpers/a.spec.ts', 'x/not-a-test.ts'):
        write(path, 'support file\n')
    result, row = ci(history(config))
    equal('the support-only suite wrote an empty report', reports(result),
          [[Path.cwd().name, 'report171.xml', []]])
    success(result, row)

elif case == 'red-first':
    config = canned([('empty', 'empty', ['**'], empty), ('red', 'red', ['**'], junit(failed))])
    write('empty/test_a.py', '# omitted\n')
    write('red/test_a.py', '# reported assertion failure\n')
    result, row = ci(history(config))
    equal('the empty report and the failing report both ran', reports(result),
          [['empty', 'report171.xml', []], ['red', 'report171.xml', [['failed171', ['failure']]]]])
    suite_red(result, row, 'red:item171::failed171')

elif case == 'open':
    anchor = '<testcase classname="test_anchor.py" name="anchor171"><ANCHOR/></testcase>'
    config = canned([('locked', 'locked', ['**/*.py'], junit(anchor)),
                     ('empty', 'empty', ['**/*.py'], empty)])
    write('locked/test_anchor.py', '\n')
    write('empty/test_a.py', '# omitted\n')
    write(config_file, config)
    ok(binary, 'init', '--lang', 'python')
    base = commit('chore: install Shipcraft for open cycle')
    git('checkout', '-qb', branch)
    write('locked/test_anchor.py', '<failure type="AssertionError"/>\n')
    ok(binary, 'red', '--base', base)
    [lock] = Path('.shipcraft/locks').glob('*.json')
    data = json.loads(lock.read_text())
    equal('open lock actually holds the failing case', (data['state'], data['failing_at_red']),
          ('open', ['locked:test_anchor.py::anchor171']))
    commit('test: genuine open RED')
    result, row = ci(base)
    equal('locked failure and the empty neighbour were both reported', reports(result),
          [['locked', 'report171.xml', [['anchor171', ['failure']]]], ['empty', 'report171.xml', []]])
    success(result, row)

elif case == 'config-change':
    config = canned([('api', 'api', ['tests/**'], empty)])
    write('api/tests/test_a.py', 'test to include with the corrected command\n')
    report('api', junit(passed), 'fixed171.xml')
    base = history(config)
    # Exercise today's committed TOML reader with CRLF, a literal string and an inline comment.
    fixed = config.replace('root = "api"', "root = 'api' # keep the root")
    fixed = fixed.replace(json.dumps(canned_command('api')), json.dumps(canned_command('api', 'fixed171.xml')))
    config_file.write_bytes(fixed.replace('\n', '\r\n').encode())
    corrected = commit('fix: select the suite that runs the tests')
    result, row = ci(base)
    equal('base command still produces an empty report', reports(result), [['api', 'report171.xml', []]])
    feature('next change\n')
    next_result, next_row = ci(corrected)
    equal('corrected command ran once it was on the base', reports(next_result),
          [['api', 'fixed171.xml', [['ran171', []]]]])
    success(next_result, next_row)
    success(result, row, warning_line(headline(1, 'api (root api, api/tests/test_a.py)')))

elif case == 'config-globs':
    config = canned(globs=['tests/**'])
    write('tests/test_integration.py', 'test deliberately outside CI\n')
    base = history(config)
    write(config_file, config.replace('test_globs = ["tests/**"]', 'test_globs = []'))
    narrowed = commit('fix: keep the integration test outside CI')
    result, row = ci(base)
    equal('base still runs its empty suite', reports(result), [[Path.cwd().name, 'report171.xml', []]])
    feature('after the glob fix\n')
    next_result, next_row = ci(narrowed)
    equal('narrowed config still runs the empty suite', reports(next_result),
          [[Path.cwd().name, 'report171.xml', []]])
    success(next_result, next_row)
    success(result, row, warning_line(headline(1, '. (root ., tests/test_integration.py)')))

elif case == 'config-removed':
    config = canned()
    write('tests/test_a.py', '# left out by base\n')
    base = history(config)
    config_file.unlink()
    commit('chore: remove the suite config')
    result, row = ci(base)
    equal('base suite still produced the empty report', reports(result),
          [[Path.cwd().name, 'report171.xml', []]])
    success(result, row, warning_line(headline(1, '. (root ., tests/test_a.py)')))

elif case == 'config-comment':
    config = canned([('api', 'pkg/api', ['tests/**'], empty), ('other', 'other', ['**'], empty)])
    write('pkg/api/tests/test_a.py', '# left out by api\n')
    write('other/test_b.py', '# left out by other\n')
    report('other', junit(passed), 'fixed171.xml')
    base = history(config)
    mismatch = []
    for label, amended, entries in [
        ('comment', config + '\n# a comment\n',
         'api (root pkg/api, pkg/api/tests/test_a.py), other (root other, other/test_b.py)'),
        ('other suite', config.replace(canned_command('other'), canned_command('other', 'fixed171.xml')),
         'api (root pkg/api, pkg/api/tests/test_a.py)'),
        ('equivalent spelling', config.replace('"pkg/api"', '"./pkg//api/"').replace('"tests/**"', '"./tests//**"'),
         'api (root pkg/api, pkg/api/tests/test_a.py), other (root other, other/test_b.py)'),
    ]:
        write(config_file, amended)
        commit('chore: change ' + label)
        result, row = ci(base)
        equal('base ran both empty reports', reports(result),
              [['api', 'report171.xml', []], ['other', 'report171.xml', []]])
        count = 1 if label == 'other suite' else 2
        actual, expected = refusal(result, row, headline(count, entries), suite_keys, suite_globs, base_note)
        if actual != expected:
            mismatch.append((label, actual, expected))
    assert not mismatch, mismatch

elif case == 'config-uncommitted':
    config = canned(globs=['tests/**'])
    write('tests/test_a.py', '# left out by committed config\n')
    base = history(config)
    write(config_file, config.replace('test_globs = ["tests/**"]', 'test_globs = []'))
    result, row = ci(base)
    equal('empty report on copy', [report[2] for report in reports(result)], [[]])
    actual, expected = refusal(result, row, headline(1, '. (root ., tests/test_a.py)'),
                               top_keys, top_globs, base_note + copy_note)
    assert actual == expected, (actual, expected)

elif case == 'config-stale':
    config = canned(xml=junit(passed))
    write('tests/test_a.py', '# overlooked only by newer base\n')
    report('.', empty, 'new-base171.xml')
    fork = history(config)
    git('checkout', '-q', 'main')
    write(config_file, config.replace(canned_command(), canned_command(source='new-base171.xml')))
    base = commit('chore: base changes its suite command')
    git('checkout', '-q', branch)
    equal('the merge base predates the base-only config change', git('merge-base', base, 'HEAD'), fork)
    result, row = ci(base)
    equal('new base command was used', reports(result), [[Path.cwd().name, 'new-base171.xml', []]])
    actual, expected = refusal(result, row, headline(1, '. (root ., tests/test_a.py)'),
                               top_keys, top_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'first-install':
    config = canned([('first', 'first-root', ['**'], empty)])
    write('first-root/test_a.py', '# first install cannot silently omit this test\n')
    base = history(config, first=True)
    result, row = ci(base)
    notice = (f"shipcraft: the base {base[:7]} has no .shipcraft.toml, so this range is judged by HEAD's "
              "(a first install is judged by the config it adds).\n").encode()
    assert result.stdout.startswith(notice) and result.stdout.count(notice) == 1 and notice not in result.stderr
    equal('HEAD suite actually ran', reports(result), [['first-root', 'report171.xml', []]])
    actual, expected = refusal(result, row, headline(1, 'first (root first-root, first-root/test_a.py)'),
                               suite_keys, suite_globs, '')
    assert actual == expected, (actual, expected)

elif case == 'dirty':
    base = history(canned())
    write('00-untracked.test.ts', '# untracked\n')
    result, row = ci(base)
    equal('empty report with only an untracked candidate', [report[2] for report in reports(result)], [[]])
    success(result, row)
    write('tests/test_tracked.py', '# tracked\n')
    git('add', 'tests/test_tracked.py')
    git('commit', '-qm', 'chore: track a test')
    result, row = ci(base)
    equal('empty report with a tracked candidate too', [report[2] for report in reports(result)], [[]])
    actual, expected = refusal(result, row, headline(1, '. (root ., tests/test_tracked.py)'),
                               top_keys, top_globs, base_note + copy_note)
    assert actual == expected, (actual, expected)

elif case in ('pr', 'pr-summary-error', 'pr-control'):
    control = case != 'pr' and case != 'pr-summary-error'
    fail_summary = case != 'pr' and not control
    config = canned([('api', 'api', ['**'], empty)], local=True)
    if not control:
        write('api/test_a.py', '# omitted by the local CI suite\n')
    history(config, publish=True)
    head = git('rev-parse', 'HEAD')
    write(state / 'sha', head + '\n')
    write(work / 'body.md', 'Offline item171 PR\n')
    if fail_summary:
        (tools / 'gh').rename(tools / 'gh-real171')
        write(tools / 'gh', '#!' + sys.executable + '\n' + '''import os, sys
from pathlib import Path
args = sys.argv[1:]
summary = args[:2] == ['pr', 'comment'] or (
    args[:1] == ['api'] and any('/issues/' in arg and arg.endswith('/comments') for arg in args)
    and any(arg in ('-f', '-F', '--input', 'POST') for arg in args))
if summary:
    Path(__file__).with_name('summary-attempt171').touch()
    os.environ['SHIPCRAFT_STUB_FAIL'] = '1'
real = str(Path(__file__).with_name('gh-real171'))
os.execv(real, [real, *args])
''')
        (tools / 'gh').chmod(0o755)
    before = len(records(log))
    result = run(binary, 'pr', '--title', 'Item 171', '--body', str(work / 'body.md'))
    rows = records(log)[before:]
    equal('PR was published on the expected HEAD', git('ls-remote', 'origin', 'refs/heads/' + branch).split()[0], head)
    equal('PR exists despite local CI refusal', len(json.loads((state / 'prs.json').read_text())), 1)
    equal('PR child ran the empty suite', reports(result), [['api', 'report171.xml', []]])
    comments = records(state / 'comments.jsonl')
    statuses = [(status['context'], status['state'], status['sha']) for status in records(state / 'statuses.jsonl')
                if status['state'] != 'pending']
    if fail_summary:
        equal('later gh summary failure', (result.returncode, rows[-1]['result'], comments,
                                          (tools / 'summary-attempt171').is_file()), (2, 'error', [], True))
    if control:
        equal('empty no-test PR reaches review and summary',
              (result.returncode, [(row['layer'], row['result']) for row in rows], statuses, len(comments)),
              (0, [('ci', 'passed'), ('review', 'passed'), ('pr', 'passed')],
               [('shipcraft/ci', 'success', head), ('shipcraft/review', 'success', head)], 2))
        assert 'APPROVE at ' + head in comments[0]['body'] and '| ci | 1 | 0 | 0 |' in comments[1]['body']
    else:
        reason = headline(1, 'api (root api, api/test_a.py)')
        actual, expected = refusal(result, rows[0], reason, suite_keys, suite_globs, base_note, child=True)
        assert actual == expected, (actual, expected)
        equal('the CI refusal skips review', [row['layer'] for row in rows], ['ci', 'pr'])
        equal('only CI published a final status', statuses, [('shipcraft/ci', 'failure', head)])
        if not fail_summary:
            ending = 'PR #1 is not ready: CI refused: ' + reason
            tail = (f'shipcraft refused: {ending}\n'
                    'Why: merging requires green CI and review on the latest PR commit\n'
                    'Next: fix what the layer reported, commit and run shipcraft pr again\n').encode()
            equal('parent PR verdict and summary',
                  (result.returncode, rows[-1]['result'], rows[-1]['code'], rows[-1]['reason'],
                   result.stderr.endswith(tail), len(comments)), (1, 'refused', 'ci-refused', ending, True, 1))
            assert '| ci | 1 | 1 | 0 |' in comments[0]['body'], comments

elif case == 'log-fails':
    config = canned(xml=junit(passed))
    report('.', empty, 'last171.xml')
    config = config.replace(json.dumps(canned_command()),
                            json.dumps(canned_command() + ' && ' + canned_command(source='last171.xml')))
    write('tests/test_a.py', '# omitted before log append fails\n')
    base = history(config)
    log.unlink(missing_ok=True)
    log.mkdir(parents=True)
    result = run(binary, 'ci', '--base', base)
    equal('the final run overwrote the earlier nonempty report', reports(result),
          [[Path.cwd().name, 'report171.xml', [['ran171', []]]], [Path.cwd().name, 'last171.xml', []]])
    assert log.is_dir()
    actual, expected = refusal(result, None, headline(1, '. (root ., tests/test_a.py)'),
                               top_keys, top_globs, base_note)
    assert actual == expected, (actual, expected)

elif case == 'docs':
    spec = (acceptance.parent / 'docs/spec.md').read_text()
    links = re.findall(r'\]\(spec/(item-\d+\.md)\)', spec)
    equal('CI item link order', links[links.index('item-97.md') + 1:][:2], ['item-168.md', 'item-171.md'])
    section2 = spec.split('\n## 2.', 1)[1].split('\n## 3.', 1)[0]
    assert 'unless the range itself changes that suite in `.shipcraft.toml` (`suite-empty`, item 171)' in section2
    code = next(line for line in spec.splitlines() if line.startswith('| `suite-empty` |'))
    assert all(text in code for text in ('holds no case', 'no open cycle', 'unchanged by the range', 'item 171')), code
    section11 = spec.split('## 11. Versioning', 1)[1]
    [contract] = re.findall(r'This contract is \*\*([\d.]+)\*\*', section11)
    manifest = tomllib.loads((acceptance.parent / 'nucleo/Cargo.toml').read_text())
    version = ok(binary, '--version').split()[1]
    equal('contract, manifest and binary versions', (manifest['package']['version'], version), (contract, contract))
    assert tuple(map(int, version.split('.'))) >= (2, 105, 0), version

else:
    raise AssertionError(f'unrouted item 171 case: {case}')
PY171
  pass
}
