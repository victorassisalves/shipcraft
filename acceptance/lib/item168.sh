# Item 168: suite-red explanations, through public CI and PR commands.
item168_langs() { echo core node go python; }
item168_cases() {
  local c
  if [ -z "${l:-}" ] || [ "$l" = node ]; then
    for c in real-vitest control-vitest; do echo "v1-168.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = python ]; then
    for c in real-pytest control-pytest; do echo "v1-168.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = go ]; then
    for c in real-go control-go; do echo "v1-168.$c"; done
  fi
  if [ -z "${l:-}" ] || [ "$l" = core ]; then
    for c in row list-three list-four first dirty dirty-base mixed shapes control-mixed \
      control-shapes control-empty control-open pr control-pr pr-summary-error control-pr-summary-error \
      project pnpm docs; do echo "v1-168.$c"; done
  fi
}

item168_case() {
  EXPECT="item 168: ${CASE#v1-168.}"
  v1_start codex claude
  must_accept 'suite-red contract' cmd "$PY" - "${CASE#v1-168.}" "$(command -v shipcraft)" "$CW" "$CB" "$ACEITE" <<'PY168'
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

case, binary, work, tools, acceptance = sys.argv[1:]
binary = str(Path(binary).resolve())
work, tools, acceptance = (Path(p).resolve() for p in (work, tools, acceptance))

def equal(label, actual, expected):
    assert actual == expected, f'{label}: expected {expected!r}, got {actual!r}'

def strip_ansi(output):
    return re.sub(rb'\x1b\[[0-?]*[ -/]*[@-~]', b'', output)

def write(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding='utf-8')

def run(*args, timeout=120):
    result = subprocess.run(args, capture_output=True, timeout=timeout)
    print(f'$ {shlex.join(args)} [exit {result.returncode}]\n'
          f'--- stdout ---\n{result.stdout.decode(errors="replace")}'
          f'--- stderr ---\n{result.stderr.decode(errors="replace")}', flush=True)
    return result

def git(*args):
    result = run('git', *args)
    equal(f'git {args[0]} exit', result.returncode, 0)
    return result.stdout.decode().strip()

def commit(message):
    git('add', '-A')
    git('commit', '-qm', message)

def suite(name, root, command, globs):
    return ('\n[[suite]]\n' + (f'name = {json.dumps(name)}\n' if name is not None else '')
            + f'root = {json.dumps(root)}\ncommand = {json.dumps(command)}\n'
            + f'globs = {json.dumps(globs)}\n')

def rows():
    path = Path('.git/shipcraft/runs.jsonl')
    return [json.loads(line) for line in path.read_text().split('\n') if line] if path.is_file() else []

def header(lang='python', runner='pytest'):
    return f'shipcraft_min = "0.0"\nlang = "{lang}"\nrunner = "{runner}"\n'

def records(path):
    return [json.loads(line) for line in path.read_text().split('\n') if line] if path.is_file() else []

def git_history(config, *, first=False, head_config=None, dirty=False, local=False):
    if not first:
        write('.shipcraft.toml', config)
        commit('chore: configure fixture')
    base = git('rev-parse', 'HEAD')
    if local:
        origin = tools / 'origin.git'
        git('init', '-q', '--bare', '-b', 'main', str(origin))
        write(tools / 'state/origin', str(origin) + '\n')
        git('remote', 'add', 'origin', str(origin))
        git('push', '-q', 'origin', 'main')
        git('remote', 'set-head', 'origin', 'main')
    git('checkout', '-qb', 'feature/item168')
    if first or head_config is not None:
        write('.shipcraft.toml', config if first else head_config)
    write('feature.txt', 'fixture HEAD\n')
    commit('chore: fixture HEAD')
    if dirty:
        write('feature.txt', 'uncommitted fixture bytes\n')
    return base

def ci(base, command=binary):
    before = len(rows())
    result = run(command, 'ci', '--base', base)
    [row] = rows()[before:]
    return result, row

def vitest_fixture(missing_setup):
    install = run('npm', 'install', '--no-audit', '--no-fund', '--loglevel=error', 'vitest@2.1.9',
                  timeout=int(os.environ.get('SHIPCRAFT_ACCEPTANCE_NET_TIMEOUT', '600')))
    equal('Vitest install exit', install.returncode, 0)
    config = header('node', 'vitest')
    for name in ('api', 'web'):
        root = f'packages/{name}'
        write(f'{root}/vitest.config.mts',
              'export default { test: { minWorkers: 1, maxWorkers: 1, setupFiles: ["./setup.ts"] } };\n')
        if not missing_setup:
            write(f'{root}/setup.ts', 'process.env.ITEM168_SETUP = "ready";\n')
        write(f'{root}/test/a.test.ts',
              'import { it, expect } from "vitest";\n'
              f'it("{name} ran", () => expect(process.env.ITEM168_SETUP).toBe("fixture assertion failure"));\n')
        config += suite(name, root,
                        'node ../../node_modules/vitest/vitest.mjs run --reporter=default '
                        '--reporter=junit --outputFile.junit={junit}', ['**/*.test.ts'])
    return config

def pytest_fixture(broken_import):
    Path('tests/test_smoke.py').unlink()
    for name in ('a', 'c'):
        write(f'tests/test_{name}.py', f'def test_healthy_{name}():\n    assert True\n')
    write('tests/test_b.py', 'import missing_module168\n' if broken_import else
          'def test_body168():\n    assert False\n')
    command = shlex.join([shutil.which('pytest'), '-q', '-p', 'no:cacheprovider', '--junitxml={junit}', 'tests'])
    return (header() + 'test_globs = ["tests/**/*.py"]\n'
            + f'test_command = {json.dumps(command)}\n')

def go_fixture(build_failure):
    for name in ('a', 'b'):
        body = 'missing168()' if build_failure else f't.Fatal("body {name} failed")'
        write(f'{name}/value_test.go', f'package {name}\nimport "testing"\n'
              f'func TestBody168(t *testing.T) {{ {body} }}\n')
    gotestsum = str(Path(os.environ['GOBIN']) / 'gotestsum')
    command = shlex.join([gotestsum, '--junitfile', '{junit}', '--', '-count=1', './a', './b'])
    return header('go', 'gotestsum') + suite('go168', '.', command, ['**/*_test.go'])

def junit(*groups):
    return '<testsuites>' + ''.join(
        f'<testsuite name="{parent}">{body}</testsuite>' for parent, body in groups
    ) + '</testsuites>'

def testcase(classname, name, outcome=''):
    return f'<testcase classname="{classname}" name="{name}">{outcome}</testcase>'

def report(root, xml):
    write(Path(root) / 'fixture168.xml', xml)

def canned(suites, *, local=False):
    write('runner168.py', '''import os, sys
from pathlib import Path
source, target = map(Path, sys.argv[1:])
if os.environ.get('ITEM168_OPEN_WEB') and Path.cwd().name == 'web':
    source = Path('load168.xml')
if Path('fixture168.xml').is_file() and Path('anchor.case').is_file():
    text = source.read_text().replace('<ANCHOR/>', Path('anchor.case').read_text().strip())
else:
    text = source.read_text()
target.write_text(text)
print('stdout168 fixture: ' + Path.cwd().name, flush=True)
print('stderr168 fixture: ' + Path.cwd().name, file=sys.stderr, flush=True)
# Exercise JUnit-driven refusal even though the command exits zero.
''')
    config = header() + ('[execution]\nci = "local"\nreview = "local"\n' if local else '')
    for name, root, xml in suites:
        report(root, xml)
        command = shlex.join([sys.executable, os.path.relpath('runner168.py', root), 'fixture168.xml', '{junit}'])
        config += suite(name, root, command, ['**/*.case'])
    return config

def project_install(package_manager):
    package = {'name': 'fixture168', 'devDependencies': {'shipcraft': '*'}}
    if package_manager == 'pnpm':
        package['packageManager'] = 'pnpm@10.0.0'
        write('pnpm-lock.yaml', 'lockfileVersion: "9.0"\n')
        stub = tools / 'pnpm'
        write(stub, '#!/bin/sh\nexit 79\n')
        stub.chmod(0o755)
    write('package.json', json.dumps(package) + '\n')
    link = Path('node_modules/.bin/shipcraft')
    if not link.is_file():
        with Path('.gitignore').open('a') as f:
            f.write('node_modules/\n')
        target = Path('node_modules/shipcraft/bin/shipcraft')
        target.parent.mkdir(parents=True)
        shutil.copy2(binary, target)
        link.parent.mkdir(parents=True)
        link.symlink_to('../shipcraft/bin/shipcraft')
    return str(link.absolute())

def refusal(result, row, expected_reason, expected_why, expected_next, failed, *, tail=True):
    expected = f'shipcraft refused: {expected_reason}\nWhy: {expected_why}\nNext: {expected_next}\n'.encode()
    token = b'shipcraft refused: '
    stream = result.stderr
    start = stream.find(token)
    observed = stream[start:] if start >= 0 else b''
    if not tail:
        observed = b''.join(observed.splitlines(keepends=True)[:3])
    wrong_stream = any(line in result.stdout.splitlines(keepends=True) for line in expected.splitlines(keepends=True))
    return ((result.returncode, wrong_stream or token in result.stdout, observed,
             row['layer'], row['result'], row['code'], row['reason'], row['failed'], row['failed_count']),
            (1, False, expected, 'ci', 'refused', 'suite-red', expected_reason, failed, len(failed)))

def pr_fixture(config, *, fail_summary=False):
    state = tools / 'state'
    git_history(config, local=True)
    head = git('rev-parse', 'HEAD')
    write(state / 'sha', head + '\n')
    write(work / 'body.md', 'Offline item168 publication fixture\n')
    os.environ['XDG_STATE_HOME'] = str(work / 'state-xdg')
    if fail_summary:
        (tools / 'gh').rename(tools / 'gh-real168')
        write(tools / 'gh', '#!' + sys.executable + '\n' + '''import os, sys
from pathlib import Path
args = sys.argv[1:]
summary = args[:2] == ['pr', 'comment'] or (
    args[:1] == ['api'] and any('/issues/' in arg and arg.endswith('/comments') for arg in args)
    and any(arg in ('-f', '-F', '--input', 'POST') for arg in args))
if summary:
    Path(__file__).with_name('summary-attempt168').write_text('attempted')
    os.environ['SHIPCRAFT_STUB_FAIL'] = '1'
real = str(Path(__file__).with_name('gh-real168'))
os.execv(real, [real, *args])
''')
        (tools / 'gh').chmod(0o755)
    before = len(rows())
    result = run(binary, 'pr', '--title', 'Item 168', '--body', str(work / 'body.md'))
    measured = rows()[before:]
    equal('PR local measurement layers', [row['layer'] for row in measured], ['ci', 'pr'])
    equal('published branch HEAD', git('ls-remote', 'origin', 'refs/heads/feature/item168').split()[0], head)
    equal('published PR count', len(json.loads((state / 'prs.json').read_text())), 1)
    statuses = records(state / 'statuses.jsonl')
    equal('CI final status (review skipped)',
          [(r['context'], r['state'], r['description']) for r in statuses if r['state'] != 'pending'],
          [('shipcraft/ci', 'failure', 'on this machine: CI refused (shipcraft pr output says why)')])
    return result, *measured, records(state / 'comments.jsonl')

old_reason = 'the suite fails at HEAD and there is no open cycle'
old_why = 'outside an open cycle the suite stays green; a new failing test starts with RED'
old_next = 'fix the code, or open the new test cycle with `shipcraft red`'
why = ('every test file they reported failed to load or holds no test, so nothing was tested; '
       "the cause is one of those files, code they load, or the suite's root or command")
next_start = ("run the suite's command in its root and read the first error, then fix the file it names, "
              'or ')
suite_next = next_start + '`root` or `command` in .shipcraft.toml; a new test starts with '
top_next = next_start + '`test_command` in .shipcraft.toml; a new test starts with '
bare = '`shipcraft red`'
base_note = "; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base"
copy_note = '; CI judged a copy of HEAD, without your uncommitted files'
new_reason = 'there is no open cycle, and {} suite(s) ran no test at HEAD: {}'
load = testcase('test/a.ts', 'test/a.ts', '<failure message="Failed to load url"/>')
body = testcase('test/a.ts', 'inside', '<failure type="AssertionError"/>')
load_xml = junit(('test/a.ts', load))
body_xml = junit(('test/a.ts', body))

if case == 'real-vitest':
    result, row = ci(git_history(vitest_fixture(missing_setup=True)))
    equal('two actual Vitest setup failures', strip_ansi(result.stderr).count(b'Tests  no tests'), 2)
    reason = new_reason.format(2, 'api (root packages/api), web (root packages/web)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['api:test/a.test.ts::test/a.test.ts', 'web:test/a.test.ts::test/a.test.ts'])
    assert actual == expected, (actual, expected)

elif case == 'control-vitest':
    result, row = ci(git_history(vitest_fixture(missing_setup=False)))
    actual, expected = refusal(result, row, old_reason, old_why, old_next,
                               ['api:test/a.test.ts::api ran', 'web:test/a.test.ts::web ran'])
    assert actual == expected, (actual, expected)

elif case == 'real-pytest':
    result, row = ci(git_history(pytest_fixture(broken_import=True)))
    equal('pytest stopped at the broken import', b'No module named' in strip_ansi(result.stderr), True)
    reason = new_reason.format(1, '. (root .)')
    actual, expected = refusal(result, row, reason, why, top_next + bare + base_note, ['tests.test_b'])
    assert actual == expected, (actual, expected)

elif case == 'control-pytest':
    result, row = ci(git_history(pytest_fixture(broken_import=False)))
    equal('pytest ran the other modules', b'1 failed, 2 passed' in strip_ansi(result.stderr), True)
    actual, expected = refusal(result, row, old_reason, old_why, old_next, ['tests.test_b::test_body168'])
    assert actual == expected, (actual, expected)

elif case == 'real-go':
    result, row = ci(git_history(go_fixture(build_failure=True)))
    equal('gotestsum compiled both broken packages', strip_ansi(result.stderr).count(b'undefined: missing168'), 2)
    reason = new_reason.format(1, 'go168 (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note, ['go168:TestMain'])
    assert actual == expected, (actual, expected)

elif case == 'control-go':
    result, row = ci(git_history(go_fixture(build_failure=False)))
    stderr = strip_ansi(result.stderr)
    equal('gotestsum ran both body failures', all(f'body {name} failed'.encode() in stderr for name in ('a', 'b')), True)
    actual, expected = refusal(result, row, old_reason, old_why, old_next,
                               ['go168:example.com/textutil/a::TestBody168', 'go168:example.com/textutil/b::TestBody168'])
    assert actual == expected, (actual, expected)

elif case == 'row':
    result, row = ci(git_history(canned([('api', '.', load_xml)])))
    equal('runner streams', (b'stdout168 fixture:' in result.stderr, b'stderr168 fixture:' in result.stderr,
                              b'stdout168 fixture:' in result.stdout, b'stderr168 fixture:' in result.stdout),
          (True, True, False, False))
    equal('CI attribution', (row['commit'], row['branch'], row['docs_only'], row['suite_in_checks'], row.get('locks', [])),
          (git('rev-parse', 'HEAD'), 'feature/item168', False, False, []))
    reason = new_reason.format(1, 'api (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note, ['api:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'list-three':
    config = canned([('z\teta', 'path with space', load_xml), (None, 'quebec', load_xml),
                     ('é\u2029end', 'alpha\u2028beta', load_xml)])
    reason = new_reason.format(3, r'z\teta (root path with space), quebec (root quebec), é\u{2029}end (root alpha\u{2028}beta)')
    result, row = ci(git_history(config))
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['test/a.ts::test/a.ts', 'z\teta:test/a.ts::test/a.ts', 'é\u2029end:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'list-four':
    config = canned([(name, name, load_xml) for name in ('zulu', 'yankee', 'alpha', 'bravo')])
    result, row = ci(git_history(config))
    reason = new_reason.format(4, 'zulu (root zulu), yankee (root yankee), alpha (root alpha) and 1 more')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['alpha:test/a.ts::test/a.ts', 'bravo:test/a.ts::test/a.ts',
                                'yankee:test/a.ts::test/a.ts', 'zulu:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'first':
    base = git_history(canned([('first', '.', load_xml)]), first=True)
    result, row = ci(base)
    notice = (f"shipcraft: the base {base[:7]} has no .shipcraft.toml, so this range is judged by HEAD's "
              "(a first install is judged by the config it adds).\n"
              f'shipcraft: 1 commit(s) checked in {base[:7]}..HEAD\n')
    equal('first install notice before commit check on stdout', result.stdout, notice.encode())
    reason = new_reason.format(1, 'first (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare, ['first:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'dirty':
    result, row = ci(git_history(canned([('copy', '.', load_xml)]), first=True, dirty=True))
    reason = new_reason.format(1, 'copy (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + copy_note, ['copy:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'dirty-base':
    config = canned([('base168', 'base-root', load_xml)])
    head_config = config.replace('name = "base168"', 'name = "head168"').replace('root = "base-root"', 'root = "."')
    result, row = ci(git_history(config, head_config=head_config, dirty=True))
    reason = new_reason.format(1, 'base168 (root base-root)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note + copy_note,
                               ['base168:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'mixed':
    result, row = ci(git_history(canned([('body', 'body', body_xml), ('load', 'load', load_xml)])))
    reason = new_reason.format(1, 'load (root load)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['body:test/a.ts::inside', 'load:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'shapes':
    table = [
        ('project-path', 'packages/a/test/a.test.ts',
         testcase('packages/a/test/a.test.ts', 'test/a.test.ts', '<failure/>'),
         'probe:packages/a/test/a.test.ts::test/a.test.ts'),
        ('pytest-prefix', 'pytest', testcase('pk', 'tests.test_b', '<error message="collection failure"/>'),
         'probe:pk::tests.test_b'),
        ('setup-failed', 'go', testcase('.', 'TestMain',
         '<failure>earlier output&#xA;FAIL&#x9;ex.com/m/a [setup failed]&#xD;&#xA;　&#xA;</failure>'),
         'probe:.::TestMain'),
        ('decoded-xml', 'file&amp;name', testcase('file&#x26;name', 'file&amp;name',
         '<failure type="Error">message</failure>'), 'probe:file&name::file&name'),
        ('joined-cdata', 'go', testcase('.', 'TestMain',
         '<failure>output\nFA<![CDATA[IL]]>&#x9;ex.com/m/a [build failed]</failure>'), 'probe:.::TestMain'),
    ]
    base = git_history(canned([('probe', '.', load_xml)]))
    mismatches = []
    for label, parent, node, failed in table:
        report('.', junit((parent, node)))
        commit('chore: exercise ' + label)
        result, row = ci(base)
        reason = new_reason.format(1, 'probe (root .)')
        actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note, [failed])
        if actual != expected:
            mismatches.append((label, actual, expected))
    assert not mismatches, mismatches

elif case == 'control-mixed':
    table = [
        ('passing sibling', load + testcase('test/a.ts', 'passed')),
        ('skipped sibling', load + testcase('test/a.ts', 'skipped', '<skipped/>')),
        ('retry passes', load + testcase('test/a.ts', 'test/a.ts')),
    ]
    base = git_history(canned([('probe', '.', load_xml)]))
    for label, nodes in table:
        report('.', junit(('test/a.ts', nodes)))
        commit('chore: exercise ' + label)
        result, row = ci(base)
        actual, expected = refusal(result, row, old_reason, old_why, old_next, ['probe:test/a.ts::test/a.ts'])
        assert actual == expected, (label, actual, expected)

elif case == 'control-shapes':
    table = [
        ('wrong suite', 'other.ts', load, 'test/a.ts::test/a.ts'),
        ('assertion type', 'test/a.ts', testcase('test/a.ts', 'test/a.ts',
         '<failure type="AssertionError: body"/>'), 'test/a.ts::test/a.ts'),
        ('typecheck text', 'test/a.ts', testcase('test/a.ts', 'test/a.ts',
         '<failure>&#x2003;<![CDATA[TypeCheck]]>Error: body</failure>'), 'test/a.ts::test/a.ts'),
        ('second failure has assertion', 'test/a.ts', load.replace('</testcase>',
         '<failure type="AssertionError"/></testcase>'), 'test/a.ts::test/a.ts'),
        ('error plus load shape', 'test/a.ts', load.replace('</testcase>',
         '<error message="fixture failed"/></testcase>'), 'test/a.ts::test/a.ts'),
        ('fixture error', 'pytest', testcase('pk', 'tests.test_b', '<error message="fixture failed"/>'),
         'pk::tests.test_b'),
        ('Go marker in middle', 'go', testcase('', 'TestMain',
         '<failure>FAIL&#x9;ex.com/m/a [setup failed]\nFAIL&#x9;ex.com/m/a&#x9;0.140s</failure>'), 'TestMain'),
        ('group failure', 'test/a.ts', testcase('test/a.ts', 'group168',
         '<failure type="Error" message="beforeAll failed"/>'), 'test/a.ts::group168'),
    ]
    base = git_history(canned([('probe', '.', body_xml)]))
    for label, parent, node, failed in table:
        report('.', junit((parent, node)))
        commit('chore: exercise ' + label)
        result, row = ci(base)
        actual, expected = refusal(result, row, old_reason, old_why, old_next, ['probe:' + failed])
        assert actual == expected, (label, actual, expected)

    for manager, invocation in [('npm', 'npx -- shipcraft'), ('pnpm', 'pnpm exec shipcraft')]:
        installed = project_install(manager)
        report('.', body_xml)
        commit('chore: configure ' + manager)
        status = run(installed, 'status')
        assert status.returncode == 0 and f'run `{invocation} init`'.encode() in status.stdout, (manager, status)
        result, row = ci(base, installed)
        next_line = f'fix the code, or open the new test cycle with `{invocation} red`'
        actual, expected = refusal(result, row, old_reason, old_why, next_line, ['probe:test/a.ts::inside'])
        assert actual == expected, (manager, actual, expected)

elif case == 'control-empty':
    result, row = ci(git_history(canned([('empty168', 'empty-root', junit(('empty', '')))])))
    assert (result.returncode, row['result'], row['code'], row.get('failed'), row.get('failed_count')) == (
        0, 'passed', '', None, None), row
    assert b'shipcraft: CI ok.\n' in result.stdout and b'fixture: empty-root' in result.stderr, result
    assert b'shipcraft refused:' not in result.stdout + result.stderr, result

elif case == 'control-open':
    api = junit(('anchor.case', testcase('anchor.case', 'check', '<ANCHOR/>')))
    config = canned([('api', 'api', api), ('web', 'web', junit(('web', '')))])
    write('web/load168.xml', load_xml)
    write('api/anchor.case', '\n')
    write('.shipcraft.toml', config)
    equal('fixture init', run(binary, 'init', '--lang', 'python').returncode, 0)
    commit('chore: install item168 fixture')
    base = git('rev-parse', 'HEAD')
    git('checkout', '-qb', 'feature/item168')
    write('api/anchor.case', '<failure/>\n')
    equal('fixture RED exit', run(binary, 'red', '--base', base).returncode, 0)
    [lock] = list(Path('.shipcraft/locks').glob('*.json'))
    data = json.loads(lock.read_text())
    equal('genuine open RED and exact input', (data['state'], data['failing_at_red']), ('open', ['api:anchor.case::check']))
    commit('test: lock the API case')
    os.environ['ITEM168_OPEN_WEB'] = '1'
    result, row = ci(base)
    assert (result.returncode, row['result'], row['code']) == (0, 'passed', ''), row
    assert b'shipcraft: CI ok.\n' in result.stdout and b'fixture: api' in result.stderr, result
    assert b'shipcraft refused:' not in result.stdout + result.stderr, result

elif case == 'pr':
    result, row, pr, comments = pr_fixture(canned([('api', '.', load_xml)], local=True))
    reason = new_reason.format(1, 'api (root .)')
    assert len(comments) == 1 and '| ci | 1 | 1 | 0 |' in comments[0]['body'], comments
    assert reason not in comments[0]['body'] and old_reason not in comments[0]['body'], comments
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['api:test/a.ts::test/a.ts'], tail=False)
    assert actual == expected, (actual, expected)
    ending = 'PR #1 is not ready: CI refused: ' + reason
    assert (pr['code'], pr['reason'], b'\n'.join(result.stderr.split(b'\n')[-4:])) == (
        'ci-refused', ending, ('shipcraft refused: ' + ending + '\n'
        'Why: merging requires green CI and review on the latest PR commit\n'
        'Next: fix what the layer reported, commit and run shipcraft pr again\n').encode()), (pr, result)

elif case == 'control-pr':
    result, row, pr, comments = pr_fixture(canned([('api', '.', body_xml)], local=True))
    assert len(comments) == 1 and '| ci | 1 | 1 | 0 |' in comments[0]['body'], comments
    assert old_reason not in comments[0]['body'], comments
    actual, expected = refusal(result, row, old_reason, old_why, old_next, ['api:test/a.ts::inside'], tail=False)
    assert actual == expected, (actual, expected)
    ending = 'PR #1 is not ready: CI refused: ' + old_reason
    assert (pr['code'], pr['reason'], b'\n'.join(result.stderr.split(b'\n')[-4:])) == (
        'ci-refused', ending, ('shipcraft refused: ' + ending + '\n'
        'Why: merging requires green CI and review on the latest PR commit\n'
        'Next: fix what the layer reported, commit and run shipcraft pr again\n').encode()), (pr, result)

elif case == 'pr-summary-error':
    result, row, pr, comments = pr_fixture(canned([('api', '.', load_xml)], local=True), fail_summary=True)
    equal('later summary publication fails', (result.returncode, pr['result'], comments,
          (tools / 'summary-attempt168').read_text()), (2, 'error', [], 'attempted'))
    reason = new_reason.format(1, 'api (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + bare + base_note,
                               ['api:test/a.ts::test/a.ts'], tail=False)
    assert actual[1:] == expected[1:], (actual, expected)

elif case == 'control-pr-summary-error':
    result, row, pr, comments = pr_fixture(canned([('api', '.', body_xml)], local=True), fail_summary=True)
    equal('later summary publication fails', (result.returncode, pr['result'], comments,
          (tools / 'summary-attempt168').read_text()), (2, 'error', [], 'attempted'))
    actual, expected = refusal(result, row, old_reason, old_why, old_next, ['api:test/a.ts::inside'], tail=False)
    assert actual[1:] == expected[1:], (actual, expected)

elif case == 'project':
    config = canned([('project', '.', load_xml)])
    installed = project_install('npm')
    result, row = ci(git_history(config), installed)
    reason = new_reason.format(1, 'project (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + '`npx -- shipcraft red`' + base_note,
                               ['project:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'pnpm':
    config = canned([('project', '.', load_xml)])
    installed = project_install('pnpm')
    result, row = ci(git_history(config), installed)
    reason = new_reason.format(1, 'project (root .)')
    actual, expected = refusal(result, row, reason, why, suite_next + '`pnpm exec shipcraft red`' + base_note,
                               ['project:test/a.ts::test/a.ts'])
    assert actual == expected, (actual, expected)

elif case == 'docs':
    spec = (acceptance.parent / 'docs/spec.md').read_text()
    links = re.findall(r'\]\(spec/(item-\d+\.md)\)', spec)
    previous = links.index('item-97.md')
    row = next(line for line in spec.splitlines() if line.startswith('|') and '`suite-red`' in line)
    version = run(binary, '--version').stdout.decode().split()[1]
    section_two = re.split(r'^## 2\. ', spec, flags=re.M)[1].split('\n## ', 1)[0]
    observed = (links[previous + 1], 'did not load' in row and 'item 168' in row,
                bool(re.search(r'\b(?:ran|run|runs) no test|did not load|failed to load', section_two)),
                re.findall(r'This contract is \*\*([\d.]+)\*\*', spec.split('## 11. Versioning', 1)[1]))
    assert observed == ('item-168.md', True, True, [version]), (observed, version)

else:
    raise AssertionError(f'unrouted case {case}')
PY168
  pass
}
