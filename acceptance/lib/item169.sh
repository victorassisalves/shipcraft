# Item 169: load failures from Jest and jest-junit, through public commands.
item169_langs() { echo node core; }
item169_cases() {
  local c
  if [ -z "${l:-}" ] || [ "$l" = node ]; then
    for c in real-ci-one real-ci-all real-red real-red-stub real-red-old real-hook-fail real-opt-out real-red-log; do
      echo "v1-169.$c"
    done
  fi
  if [ -z "${l:-}" ] || [ "$l" = core ]; then
    for c in env-ci env-red env-selected env-check-build env-override canned-all canned-mixed project dirty cap \
      control-shapes control-project pr pr-summary-error control-pr control-pr-summary-error docs; do
      echo "v1-169.$c"
    done
  fi
}
item169_case() {
  EXPECT="item 169: ${CASE#v1-169.}"
  v1_start codex claude
  must_accept 'jest suite load failures' cmd "$PY" - "${CASE#v1-169.}" "$(command -v shipcraft)" "$CW" "$CB" "$ACEITE" <<'PY169'
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path
from xml.sax.saxutils import quoteattr

case, binary, work, tools, acceptance = sys.argv[1:]
binary = str(Path(binary).resolve())
work, tools, acceptance = (Path(p).resolve() for p in (work, tools, acceptance))
variable = 'JEST_JUNIT_REPORT_TEST_SUITE_ERRORS'
os.environ.pop(variable, None)
for key in subprocess.check_output(['git', 'rev-parse', '--local-env-vars'], text=True).splitlines():
    os.environ.pop(key, None)

def write(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding='utf-8')

def run(*args):
    p = subprocess.run(args, capture_output=True, timeout=120)
    print(f'$ {shlex.join(args)} [exit {p.returncode}]\n'
          f'--- stdout ---\n{p.stdout.decode(errors="replace")}'
          f'--- stderr ---\n{p.stderr.decode(errors="replace")}', flush=True)
    return p

def git(*args):
    p = run('git', *args)
    assert p.returncode == 0, (args, p)
    return p.stdout.decode().strip()

def commit(message):
    git('add', '-A')
    git('commit', '-qm', message)

def repo(name='fixture169'):
    root = work / name
    root.mkdir()
    os.chdir(root)
    git('init', '-q', '-b', 'main')
    git('config', 'user.name', 'Acceptance169')
    git('config', 'user.email', 'acceptance169@example.invalid')

def records(path):
    path = Path(path)
    return [json.loads(line) for line in path.read_text().splitlines()] if path.is_file() else []

log = Path('.git/shipcraft/runs.jsonl')

def measured(command, layer, *args):
    before = len(records(log))
    result = run(command, layer, *args)
    [row] = records(log)[before:]
    assert row['layer'] == layer, row
    return result, row

def ci(base, command=binary):
    return measured(command, 'ci', '--base', base)

def locks():
    return [json.loads(path.read_text()) for path in Path('.shipcraft/locks').glob('*.json')]

def init(*args):
    result = run(binary, 'init', *args)
    assert result.returncode == 0, result

def branch():
    commit('chore: fixture baseline')
    base = git('rev-parse', 'HEAD')
    git('checkout', '-qb', 'feature/item169')
    return base

def head():
    write('feature.txt', 'committed169\n')
    commit('chore: fixture feature')

def clean(output):
    return re.sub(rb'\x1b\[[0-?]*[ -/]*[@-~]', b'', output)

def refusal(reason, why, next_step):
    return f'shipcraft refused: {reason}\nWhy: {why}\nNext: {next_step}\n'.encode()

def observed(result, *, followed=False):
    stdout, stderr = map(clean, (result.stdout, result.stderr))
    match = re.search(rb'^shipcraft refused: ', stderr, re.M)
    block = stderr[match.start():] if match else b''
    if followed:
        block = b''.join(block.splitlines(keepends=True)[:3])
    wrong_stream = bool(re.search(rb'^(shipcraft refused: |Why: |Next: )', stdout, re.M))
    return result.returncode, wrong_stream, block

def ci_row(row):
    return tuple(row.get(key) for key in ('result', 'code', 'reason', 'failed', 'failed_count'))

def real(files, *, opt_out=False):
    repo()
    write('.gitignore', 'node_modules/\n')
    write('package.json', json.dumps({'private': True, 'devDependencies': {
        'jest': os.getenv('SHIPCRAFT_JEST_VERSION', '29.7.0'),
        'jest-junit': os.getenv('SHIPCRAFT_JEST_JUNIT_VERSION', '16.0.0'),
    }}))
    install = run('npm', 'install', '--ignore-scripts', '--no-audit', '--no-fund', '--loglevel=error')
    assert install.returncode == 0, install
    for name, content in files.items():
        write(name, content)
    init('--lang', 'node')
    config = Path('.shipcraft.toml')
    parsed = tomllib.loads(config.read_text())
    assert parsed['runner'] == 'jest' and 'check' not in parsed and 'suite' not in parsed, parsed
    if opt_out:
        config.write_text(config.read_text().replace('test_command = "', f'test_command = "{variable}=false '))
    return branch()

def testcase(classname, name, outcome=''):
    return f'<testcase classname={quoteattr(classname)} name={quoteattr(name)}>{outcome}</testcase>'

def junit(nodes):
    return f'<testsuites><testsuite name="fixture169">{nodes}</testsuite></testsuites>'

def canned(reports, *, local=False):
    repo()
    config = 'shipcraft_min = "0.0"\n'
    if local:
        config += '[execution]\nci = "local"\nreview = "local"\n'
    write('runner169.py', '''import sys
from pathlib import Path
Path(sys.argv[1]).write_bytes(Path("fixture169.xml").read_bytes())
print("canned169:" + str(Path.cwd()), file=sys.stderr)
''')
    for name, root, nodes in reports:
        write(Path(root) / 'fixture169.xml', junit(nodes))
        command = shlex.join([sys.executable, os.path.relpath('runner169.py', root), '{junit}'])
        config += ('\n[[suite]]\n' + f'name = {json.dumps(name)}\nroot = {json.dumps(root)}\n'
                   f'command = {json.dumps(command)}\nglobs = ["**/*.case"]\n')
    write('.shipcraft.toml', config)
    init('--lang', 'python')
    return branch()

def project_install():
    write('package.json', json.dumps({'name': 'fixture169', 'devDependencies': {'shipcraft': '*'}}))
    write('.gitignore', 'node_modules/\n')
    link = Path('node_modules/.bin/shipcraft')
    target = Path('node_modules/shipcraft/bin/shipcraft')
    target.parent.mkdir(parents=True)
    shutil.copy2(binary, target)
    link.parent.mkdir()
    link.symlink_to('../shipcraft/bin/shipcraft')
    return str(link.absolute())

def observer(name, *, override=False):
    repo(name)
    write('observer169.py', '''import json, os, sys
from pathlib import Path
from xml.etree import ElementTree as E
kind, trace, *args = sys.argv[1:]
line = [kind, os.getenv("JEST_JUNIT_REPORT_TEST_SUITE_ERRORS"), os.getenv("SHIPCRAFT_STEP"),
        "SHIPCRAFT_FILES" in os.environ, "SHIPCRAFT_CASES" in os.environ, str(Path.cwd())]
with Path(trace).open("a") as output:
    print(json.dumps(line), file=output)
if kind == "suite":
    suite = E.Element("testsuite")
    for path in sorted(Path("tests").glob("*.case")):
        node = E.SubElement(suite, "testcase", classname=str(path), name=path.stem, file=str(path))
        if path.name != "baseline.case" and Path("value").read_text().strip() != path.read_text().strip():
            E.SubElement(node, "failure", message="assertion169")
    E.ElementTree(suite).write(args[0], encoding="utf-8")
''')
    trace = work / (name + '.jsonl')
    command = shlex.join([sys.executable, 'observer169.py'])
    command_for = lambda kind: command + ' ' + kind + ' ' + shlex.quote(str(trace))
    suite_command = command_for('suite') + ' {junit}'
    if override:
        suite_command = f'{variable}=false ' + suite_command
    init('--lang', 'other', '--command', suite_command, '--glob', 'tests/**')
    write('.shipcraft.toml', 'shipcraft_min = "0.0"\n'
          f'test_command = {json.dumps(suite_command)}\ntest_globs = ["tests/**"]\nfilter = "command"\n'
          f'check = {json.dumps(command_for("check"))}\n'
          f'[build]\ncommand = {json.dumps(command_for("build"))}\n')
    write('tests/baseline.case', '0\n')
    write('value', '0\n')
    return branch(), trace

def without_build():
    path = Path('.shipcraft.toml')
    path.write_text(path.read_text().split('[build]')[0])
    commit('chore: use CI copy without build')
    return git('rev-parse', 'HEAD')

def pr(base, *, fail_summary=False):
    state = tools / 'state'
    origin = tools / 'origin.git'
    git('init', '-q', '--bare', '-b', 'main', str(origin))
    write(state / 'origin', str(origin) + '\n')
    git('remote', 'add', 'origin', str(origin))
    git('push', '-q', 'origin', f'{base}:refs/heads/main')
    git('remote', 'set-head', 'origin', 'main')
    head_sha = git('rev-parse', 'HEAD')
    write(state / 'sha', head_sha + '\n')
    body = work / 'body.md'
    write(body, 'Offline fixture for Jest load failures.\n')
    os.environ['XDG_STATE_HOME'] = str(work / 'xdg')
    if fail_summary:
        (tools / 'gh').rename(tools / 'gh-original169')
        write(tools / 'gh', '#!' + sys.executable + '\n' + '''import os, sys
from pathlib import Path
args = sys.argv[1:]
is_summary = args[:2] == ["pr", "comment"] or (
    args[:1] == ["api"] and any("/issues/" in arg and arg.endswith("/comments") for arg in args)
    and any(arg in ("-f", "-F", "--input", "POST") for arg in args))
here = Path(__file__).parent
if is_summary:
    (here / "summary169").write_text("attempted")
    os.environ["SHIPCRAFT_STUB_FAIL"] = "1"
real = str(here / "gh-original169")
os.execv(real, [real, *args])
''')
        (tools / 'gh').chmod(0o755)
    before = len(records(log))
    result = run(binary, 'pr', '--title', 'Item 169', '--body', str(body))
    ci_event, pr_event = records(log)[before:]
    remote_sha = git('ls-remote', 'origin', 'refs/heads/feature/item169').split()[0]
    statuses = [(r['context'], r['state']) for r in records(state / 'statuses.jsonl') if r['state'] != 'pending']
    return result, ci_event, pr_event, records(state / 'comments.jsonl'), remote_sha == head_sha, statuses

ordinary = 'the suite fails at HEAD and there is no open cycle'
ordinary_why = 'outside an open cycle the suite stays green; a new failing test starts with RED'
ordinary_next = 'fix the code, or open the new test cycle with `shipcraft red`'
zero_why = ('every test file they reported failed to load or holds no test, so nothing was tested; '
            "the cause is one of those files, code they load, or the suite's root or command")
red_reason = 'the suite errored before assertions in: Test suite failed to run::test/bad.test.js'
red_why = 'RED fails on an assertion describing behavior; a collection or import error proves nothing'
red_next = ('create the stub: export the function with the right signature and body '
            '`throw new Error("not implemented")`; then run `shipcraft red` again')
kind = 'Test suite failed to run'
bad_id = kind + '::test/bad.test.js'
healthy = 'test("healthy169", () => expect(1).toBe(1));\n'
broken = 'require("./does-not-exist169");\n'
pass_node = testcase('body', 'passed')
ordinary_node = testcase('body', 'assertion', '<failure type="AssertionError"/>')
load_error = testcase(kind, 'test/bad.test.js', '<error message="Cannot find module"/>')
load_failure = testcase(kind, 'test/bad.test.js', '<failure message="Cannot find module"/>')

def zero_next(keys):
    return ("run the suite's command in its root and read the first error, then fix the file it names, or "
            + keys + ' in .shipcraft.toml; a new test starts with `shipcraft red`'
            "; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base")

def mixed_next(count, command='shipcraft', suffix=''):
    return (f'fix the code, or open the new test cycle with `{command} red`; '
            f'jest could not run {count} file(s) ("Test suite failed to run"): '
            'fix each, or leave it out in jest\'s own config (testPathIgnorePatterns)' + suffix)

if case == 'real-ci-one':
    base = real({'test/healthy.test.js': healthy})
    write('test/bad.test.js', broken)
    commit('test: one file cannot load')
    result, row = ci(base)
    assert re.search(rb'FAIL +test/bad\.test\.js', clean(result.stderr)) and re.search(rb'PASS +test/healthy\.test\.js', clean(result.stderr)), result
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(ordinary, ordinary_why, mixed_next(1))), ('refused', 'suite-red', ordinary, [bad_id], 1)
    assert actual == expected, (actual, expected)

elif case == 'real-ci-all':
    base = real({'test/bad.test.js': broken})
    head()
    result, row = ci(base)
    assert re.search(rb'FAIL +test/bad\.test\.js', clean(result.stderr)), result
    reason = 'there is no open cycle, and 1 suite(s) ran no test at HEAD: . (root .)'
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(reason, zero_why, zero_next('`test_command`'))), ('refused', 'suite-red', reason, [bad_id], 1)
    assert actual == expected, (actual, expected)

elif case == 'real-red':
    base = real({'test/healthy.test.js': healthy})
    write('test/bad.test.js', broken)
    result, row = measured(binary, 'red', '--base', base)
    assert b'Cannot find module' in clean(result.stderr) and not locks(), (result, locks())
    actual = observed(result), tuple(row.get(k) for k in ('result', 'code', 'reason', 'selection', 'selected_files', 'fallback', 'lock'))
    expected = (1, False, refusal(red_reason, red_why, red_next)), ('refused', 'error-before-assertions', red_reason, 'all', 1, 'file without cases', '')
    assert actual == expected, (actual, expected)

elif case == 'real-red-stub':
    base = real({'test/healthy.test.js': healthy})
    write('value.js', 'exports.value = () => { throw new Error("not implemented"); };\n')
    write('test/bad.test.js', 'const {value} = require("../value"); test("value169", () => expect(value()).toBe(9));\n')
    result, row = measured(binary, 'red', '--base', base)
    assert (result.returncode, row['selection'], locks()[0]['failing_at_red']) == (0, 'changed', ['test/bad.test.js:: value169']), (result, row, locks())
    commit('test: lock the stub case')
    write('value.js', 'exports.value = () => 9;\n')
    commit('fix: implement fixture value')
    assert locks()[0]['state'] == 'closed', locks()

elif case == 'real-red-old':
    base = real({'test/old.test.js': broken, 'test/healthy.test.js': healthy})
    write('test/bad.test.js', 'test("new169", () => expect(1).toBe(2));\n')
    result, row = measured(binary, 'red', '--base', base)
    assert (result.returncode, row['selection'], row['fallback'], locks()[0]['failing_at_red']) == (0, 'changed', None, ['test/bad.test.js:: new169']), (result, row, locks())
    assert b'Cannot find module' not in clean(result.stderr), result

elif case == 'real-hook-fail':
    base = real({'test/hooks.test.js': 'beforeAll(() => { throw new Error("before169"); });\n'
                 'test("first", () => {}); test("second", () => {});\n'})
    head()
    result, row = ci(base)
    assert b'before169' in clean(result.stderr), result
    assert (observed(result), ci_row(row)) == ((1, False, refusal(ordinary, ordinary_why, ordinary_next)),
        ('refused', 'suite-red', ordinary, ['test/hooks.test.js:: first', 'test/hooks.test.js:: second'], 2)), (result, row)

elif case == 'real-opt-out':
    os.environ[variable] = 'true'
    base = real({'test/healthy.test.js': healthy, 'test/bad.test.js': broken}, opt_out=True)
    head()
    result, row = ci(base)
    assert b'Cannot find module' in clean(result.stderr) and re.search(rb'PASS +test/healthy\.test\.js', clean(result.stderr)), result
    assert (result.returncode, ci_row(row)) == (0, ('passed', '', None, None, None)), (result, row)
    assert b'shipcraft: CI ok.\n' in clean(result.stdout), result

elif case == 'real-red-log':
    base = real({'test/healthy.test.js': healthy})
    write('test/bad.test.js', 'throw new Error("top169");\n')
    assert log.is_file(), log
    log.unlink()
    log.mkdir()
    result = run(binary, 'red', '--base', base)
    assert b'top169' in clean(result.stderr) and log.is_dir() and not locks(), (result, locks())
    # A best-effort log warning, if printed, may precede or follow the refusal.
    assert observed(result, followed=True) == (1, False, refusal(red_reason, red_why, red_next)), result

elif case == 'env-ci':
    mismatches = []
    for label, inherited, dirty in [('clean absent', None, False), ('copy false', 'false', True),
                                    ('clean false', 'false', False), ('copy absent', None, True)]:
        os.environ.pop(variable, None)
        if inherited is not None:
            os.environ[variable] = inherited
        _, trace = observer(label.replace(' ', '-'))
        base = without_build()
        head()
        if dirty:
            write('feature.txt', 'uncommitted169\n')
        result, row = ci(base)
        seen = records(trace)
        [suite] = [entry for entry in seen if entry[0] == 'suite']
        assert (result.returncode, row['result'], suite[2:5], Path(suite[5]).resolve() != Path.cwd()) == (0, 'passed', ['ci', False, False], dirty), (label, result, row, seen)
        if suite[1] != 'true':
            mismatches.append((label, seen))
    assert not mismatches, mismatches

elif case == 'env-red':
    mismatches = []
    for label, inherited in [('absent', None), ('false', 'false')]:
        os.environ.pop(variable, None)
        if inherited is not None:
            os.environ[variable] = inherited
        base, trace = observer(label)
        write('tests/new.case', '1\n')
        result, row = measured(binary, 'red', '--all', '--base', base)
        seen = records(trace)
        assert (result.returncode, row['fallback'], locks()[0]['failing_at_red']) == (0, '--all', ['tests/new.case::new']), (label, result, row, locks())
        expected = [
            ['build', inherited, None, False, False], ['check', inherited, None, False, False],
            ['suite', 'true', 'red', False, False], ['suite', inherited, 'red', True, True]]
        if [entry[:5] for entry in seen] != expected:
            mismatches.append((label, seen, expected))
    assert not mismatches, mismatches

elif case == 'env-selected':
    for label, inherited in [('absent', None), ('false', 'false'), ('true', 'true')]:
        os.environ.pop(variable, None)
        if inherited is not None:
            os.environ[variable] = inherited
        base, trace = observer(label)
        os.environ.update(SHIPCRAFT_STEP='stale', SHIPCRAFT_FILES='/stale-files', SHIPCRAFT_CASES='/stale-cases')
        write('tests/new.case', '1\n')
        result, row = measured(binary, 'red', '--base', base)
        assert (result.returncode, row['selection'], locks()[0]['failing_at_red']) == (0, 'changed', ['tests/new.case::new']), (label, result, row, locks())
        commit('test: observer RED')
        before = len(records(trace))
        write('value', '1\n')
        commit('fix: observer GREEN')
        seen = records(trace)
        assert len(seen[:before]) >= 4 and [entry[:5] for entry in seen[:4] + seen[before:]] == [
            ['build', inherited, None, False, False], ['check', inherited, None, False, False],
            ['suite', inherited, 'red-narrowed', True, False], ['suite', inherited, 'red', True, True],
            ['suite', inherited, 'hook', True, True]], (label, seen)
        assert locks()[0]['state'] == 'closed', (label, locks())

elif case == 'env-check-build':
    for label, inherited in [('absent', None), ('false', 'false'), ('true', 'true')]:
        os.environ.pop(variable, None)
        if inherited is not None:
            os.environ[variable] = inherited
        base, trace = observer(label)
        head()
        result, row = ci(base)
        seen = records(trace)
        assert (result.returncode, row['result'], [entry[0] for entry in seen], seen[-1][2:5]) == (
            0, 'passed', ['build', 'check', 'suite'], ['ci', False, False]), (label, result, row, seen)
        assert [entry[:5] for entry in seen[:2]] == [
            ['build', inherited, None, False, False], ['check', inherited, None, False, False]], (label, seen)

elif case == 'env-override':
    os.environ[variable] = 'true'
    base, trace = observer('override', override=True)
    head()
    result, row = ci(base)
    seen = records(trace)
    assert (result.returncode, row['result'], [entry[:5] for entry in seen]) == (0, 'passed', [
        ['build', 'true', None, False, False], ['check', 'true', None, False, False],
        ['suite', 'false', 'ci', False, False]]), (result, row, seen)

elif case == 'canned-all':
    base = canned([('web', 'packages/web', load_error + load_failure + testcase(kind, 'test/no tests.js', '<error/>')),
                   ('api', 'packages/api', pass_node)])
    head()
    result, row = ci(base)
    reason = 'there is no open cycle, and 1 suite(s) ran no test at HEAD: web (root packages/web)'
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(reason, zero_why, zero_next('`root` or `command`'))), (
        'refused', 'suite-red', reason, ['web:' + bad_id, 'web:' + kind + '::test/no tests.js'], 2)
    assert actual == expected, (actual, expected)

elif case == 'canned-mixed':
    base = canned([('web', 'packages/web', pass_node + load_failure + testcase(kind, 'test/other.js', '<failure/>')),
                   ('api', 'packages/api', load_error + load_failure + pass_node + ordinary_node)])
    head()
    result, row = ci(base)
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(ordinary, ordinary_why, mixed_next(3))), (
        'refused', 'suite-red', ordinary, ['api:' + bad_id, 'api:body::assertion', 'web:' + bad_id, 'web:' + kind + '::test/other.js'], 4)
    assert actual == expected, (actual, expected)

elif case == 'project':
    base = canned([('project', '.', pass_node + load_failure)])
    installed = project_install()
    head()
    result, row = ci(base, installed)
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(ordinary, ordinary_why, mixed_next(1, 'npx -- shipcraft'))), (
        'refused', 'suite-red', ordinary, ['project:' + bad_id], 1)
    assert actual == expected, (actual, expected)

elif case == 'dirty':
    base = canned([('probe', '.', pass_node + ordinary_node + load_error)])
    head()
    write('fixture169.xml', junit(pass_node))
    result, row = ci(base)
    suffix = '; CI judged a copy of HEAD, without your uncommitted files'
    actual = observed(result), ci_row(row), Path('fixture169.xml').read_text()
    expected = (1, False, refusal(ordinary, ordinary_why, mixed_next(1, suffix=suffix))), (
        'refused', 'suite-red', ordinary, ['probe:' + bad_id, 'probe:body::assertion'], 2), junit(pass_node)
    assert actual == expected, (actual, expected)

elif case == 'cap':
    failures = ''.join(testcase('0body', f'assertion{i:02}', '<failure/>') for i in range(50))
    base = canned([('api', '.', failures + load_error + load_failure)])
    head()
    result, row = ci(base)
    actual = observed(result), ci_row(row)
    expected = (1, False, refusal(ordinary, ordinary_why, mixed_next(1))), (
        'refused', 'suite-red', ordinary,
        [f'api:0body::assertion{i:02}' for i in range(50)], 51)
    assert actual == expected, (actual, expected)

elif case == 'control-shapes':
    base = canned([('probe', '.', ordinary_node)])
    head()
    table = [
        ('trailing classname space', testcase(kind + ' ', 'bad.js', '<error/>'), ['probe:' + kind + ' ::bad.js']),
        ('empty name', testcase(kind, '', '<failure/>'), ['probe:' + kind + '::']),
        ('passing and skipped markers', testcase(kind, 'pass.js') + testcase(kind, 'skip.js', '<skipped/>'), []),
    ]
    for label, extra, failed in table:
        write('fixture169.xml', junit(ordinary_node + extra))
        commit('test: ' + label)
        result, row = ci(base)
        ids = sorted(failed + ['probe:body::assertion'])
        actual = observed(result), ci_row(row)
        expected = (1, False, refusal(ordinary, ordinary_why, ordinary_next)), ('refused', 'suite-red', ordinary, ids, len(ids))
        assert actual == expected, (label, actual, expected)

elif case == 'control-project':
    base = canned([('project', '.', pass_node + ordinary_node)])
    installed = project_install()
    head()
    write('fixture169.xml', junit(pass_node))
    result, row = ci(base, installed)
    next_step = 'fix the code, or open the new test cycle with `npx -- shipcraft red`'
    assert (observed(result), ci_row(row)) == ((1, False, refusal(ordinary, ordinary_why, next_step)),
        ('refused', 'suite-red', ordinary, ['project:body::assertion'], 1)), (result, row)

elif case == 'pr':
    base = canned([('api', '.', pass_node + load_error)], local=True)
    head()
    result, row, publication, comments, pushed, statuses = pr(base)
    ending = 'PR #1 is not ready: CI refused: ' + ordinary
    assert (result.returncode, row['layer'], publication['layer'], publication['code'], publication['reason'],
            pushed, statuses, len(comments)) == (1, 'ci', 'pr', 'ci-refused', ending, True, [('shipcraft/ci', 'failure')], 1), (result, row, publication, statuses, comments)
    assert clean(result.stderr).endswith(refusal(ending, 'merging requires green CI and review on the latest PR commit',
        'fix what the layer reported, commit and run shipcraft pr again')), result
    assert (observed(result, followed=True), ci_row(row)) == ((1, False, refusal(ordinary, ordinary_why, mixed_next(1))),
        ('refused', 'suite-red', ordinary, ['api:' + bad_id], 1)), (result, row)

elif case == 'pr-summary-error':
    base = canned([('api', '.', pass_node + load_failure)], local=True)
    head()
    result, row, publication, comments, pushed, statuses = pr(base, fail_summary=True)
    assert (result.returncode, row['layer'], publication['layer'], publication['result'], pushed, statuses, comments,
            (tools / 'summary169').read_text()) == (2, 'ci', 'pr', 'error', True, [('shipcraft/ci', 'failure')], [], 'attempted'), (result, row, publication, statuses, comments)
    assert (observed(result, followed=True), ci_row(row)) == ((2, False, refusal(ordinary, ordinary_why, mixed_next(1))),
        ('refused', 'suite-red', ordinary, ['api:' + bad_id], 1)), (result, row)

elif case == 'control-pr':
    base = canned([('api', '.', pass_node + ordinary_node)], local=True)
    head()
    result, row, publication, comments, pushed, statuses = pr(base)
    assert (publication['code'], pushed, statuses, len(comments)) == ('ci-refused', True, [('shipcraft/ci', 'failure')], 1), (publication, statuses, comments)
    assert (observed(result, followed=True), ci_row(row)) == ((1, False, refusal(ordinary, ordinary_why, ordinary_next)),
        ('refused', 'suite-red', ordinary, ['api:body::assertion'], 1)), (result, row)

elif case == 'control-pr-summary-error':
    base = canned([('api', '.', pass_node + ordinary_node)], local=True)
    head()
    result, row, publication, comments, pushed, statuses = pr(base, fail_summary=True)
    assert (publication['result'], pushed, statuses, comments, (tools / 'summary169').read_text()) == (
        'error', True, [('shipcraft/ci', 'failure')], [], 'attempted'), (publication, statuses, comments)
    assert (observed(result, followed=True), ci_row(row)) == ((2, False, refusal(ordinary, ordinary_why, ordinary_next)),
        ('refused', 'suite-red', ordinary, ['api:body::assertion'], 1)), (result, row)

elif case == 'docs':
    spec = (acceptance.parent / 'docs/spec.md').read_text()
    version = clean(run(binary, '--version').stdout).decode().split()[1]
    paragraph = ('In a run of the whole suite (`ci`\'s, and `red`\'s full first run) every suite command also gets '
                 '`JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true`, in place of an inherited value, so `jest-junit` reports '
                 'a test file that does not load as a failing case instead of leaving it out (item 169). '
                 'A value the command sets itself wins.')
    section = spec.split('### Any runner: the RED cases as files\n', 1)[1].split('### `filter`', 1)[0]
    assert paragraph in section and section.index('`SHIPCRAFT_STEP`') < section.index(paragraph), section
    assert '- [A jest test file that does not load fails the suite (item 169)](spec/item-169.md)' in section, section
    assert f'This contract is **{version}**' in spec.split('## 11. Versioning', 1)[1], version

else:
    raise AssertionError(f'unrouted case {case}')
PY169
  pass
}
