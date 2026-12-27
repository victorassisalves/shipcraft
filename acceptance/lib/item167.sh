# Item 167: public init and downstream contracts in disposable workspaces.
item167_langs() { echo node; }
item167_cases() {
  local c
  for c in real-repro real-red real-own-config real-shared-folder real-control \
    commands order sample sample-overlap named-control outside-name skip-ineligible near-config own-vitest-no-test own-vite-table canonical-list list-mismatch \
    red-green red-red red-no-test red-unknown no-test-green barred-red \
    no-test-shapes report-boundaries folder-list-unknown folder-list-invalid folder-list-no-start \
    signal timeout pipe-exit barred-names space parent-folder \
    not-ready-one not-ready-two kept-control rollback check-fails docs; do echo "v1-167.$c"; done
}

item167_case() {
  EXPECT="item 167: ${CASE#v1-167.}"
  v1_start codex claude
  must_accept 'item 167 public contract' cmd "$PY" - "${CASE#v1-167.}" "$(command -v shipcraft)" "$CW" <<'PY167'
import fcntl
import json
import re
import shutil
import time
import os
import shlex
import subprocess
import sys
from pathlib import Path
try:
    import tomllib
except ImportError:
    import tomli as tomllib

case, binary, work = sys.argv[1:]
binary = str(Path(binary).resolve())
work = Path(work).resolve()
api, web = 'packages/api', 'packages/web'
vitest = ['--no', '--', 'vitest']
reporters = ['--reporter=default', '--reporter=junit']
junit_option = '--outputFile.junit='

def equal(label, actual, expected):
    assert actual == expected, f'{label}: expected {expected!r}, got {actual!r}'

def put(path, content, mode=None):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content if isinstance(content, bytes) else content.encode())
    if mode is not None:
        path.chmod(mode)

def run(*args, env=None, code=0, timeout=100, stdout_path=None):
    if stdout_path is None:
        result = subprocess.run(args, input=b'caller input\n', capture_output=True, env=env, timeout=timeout)
    else:
        with stdout_path.open('wb') as stdout:
            result = subprocess.run(args, input=b'caller input\n', stdout=stdout,
                                    stderr=subprocess.PIPE, env=env, timeout=timeout)
        result.stdout = stdout_path.read_bytes()
    print(f'$ {shlex.join(args)} [exit {result.returncode}]\n{output(result)}', flush=True)
    if code is not None:
        equal(f'exit of {shlex.join(args)}', result.returncode, code)
    return result

def output(result):
    return (result.stdout + result.stderr).decode(errors='replace')

def git(*args, env=None):
    return run('git', *args, env=env).stdout.decode().strip()

def commit(message, env=None):
    git('add', '-A', env=env)
    git('commit', '-qm', message, env=env)

def config():
    return tomllib.loads(Path('.shipcraft.toml').read_text())

def run_rows():
    log = Path('.git/shipcraft/runs.jsonl')
    return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []

def notice_text(text):
    return text.replace('\\', '\\\\').replace('\n', '\\n').replace('\r', '\\r').replace('\t', '\\t')

def workspace(folders, *, real=False, parent='', checks=False, jest=(), install=False):
    root = work / parent / 'checkout'
    root.mkdir(parents=True)
    os.chdir(root)
    git('init', '-q', '-b', 'main')
    git('config', 'user.name', 'RED167')
    git('config', 'user.email', 'red167@example.invalid')
    put('.gitignore', 'node_modules/\n')
    deps = {'vitest': '2.1.9'}
    if install:
        deps['shipcraft'] = '2.0.0'
        put('package-lock.json', '{"lockfileVersion":3}\n')
    patterns = sorted({str(Path(folder).parent / '*') for folder in folders})
    put('package.json', json.dumps({'name': 'item167', 'private': True, 'type': 'module',
                                   'workspaces': patterns, 'devDependencies': deps}))
    if not install:
        put('pnpm-workspace.yaml', 'packages:\n' + ''.join(f'  - {json.dumps(f)}\n' for f in patterns))
    put('vitest.config.mts', '''import { defineConfig } from "vitest/config";
export default defineConfig({test: {maxWorkers: 1, minWorkers: 1, setupFiles: ["./setupTests.ts"]}});
''')
    put('setupTests.ts', 'process.env.ITEM167_SETUP = "from root";\n')
    for index, folder in enumerate(folders):
        runner = 'jest' if folder in jest else 'vitest'
        put(f'{folder}/package.json', json.dumps({'name': f'pkg{index}', 'private': True,
                                                 'type': 'module', 'devDependencies': {runner: deps[runner] if real else '*'}}))
        put(f'{folder}/src/a.test.ts', '''import {it, expect} from "vitest";
it("reads root setup", () => expect(process.env.ITEM167_SETUP).toBe("from root"));
''')
        if checks:
            put(f'{folder}/tsconfig.json', '{"compilerOptions":{"types":[]},"include":["src"]}\n')
    if real:
        run('npm', 'install', '--no-audit', '--no-fund', '--loglevel=error',
            timeout=int(os.environ.get('SHIPCRAFT_ACCEPTANCE_NET_TIMEOUT', '600')))
    return root

def check_suite(suite, folder, converted, *, check=False):
    globs = ['**/*.test.*', '**/*.spec.*', '**/__tests__/**', '**/vitest.config.*', '**/jest.config.*']
    flags = [f'./{folder}/'] if converted else []
    argv = ['npx', *vitest, 'run', *flags, *reporters, junit_option + '{junit}']
    check_argv = (['cd', './' + folder, '&&'] if converted else []) + ['npx', '--no', '--', 'tsc', '--noEmit']
    equal(f'{folder} suite name', suite['name'], Path(folder).name)
    equal(f'{folder} suite root', suite['root'], '.' if converted else folder)
    equal(f'{folder} suite command argv', shlex.split(suite['command']), argv)
    if not converted or re.fullmatch(r'[A-Za-z0-9/._-]+', folder):
        equal(f'{folder} unquoted suite command', suite['command'], ' '.join(argv))
    equal(f'{folder} suite globs', suite['globs'], [f'{folder}/{g}' for g in globs] if converted else globs)
    equal(f'{folder} suite check argv', shlex.split(suite.get('check', '')), check_argv if check else [])

if case == 'real-repro':
    workspace([api, web], real=True)
    commit('fixture before init')
    base = git('rev-parse', 'HEAD')
    run(binary, 'init')
    commit('chore: generated init')
    ci = run(binary, 'ci', '--base', base, code=None)
    row = [row for row in run_rows() if row['layer'] == 'ci'][-1]
    equal(f'CI from the generated config (last CI row: {row})', ci.returncode, 0)
    equal('CI verdict', row['result'], 'passed')
    equal('configured suite count', len(config()['suite']), 2)
    for suite, folder in zip(config()['suite'], [api, web]):
        check_suite(suite, folder, True)

elif case == 'real-red':
    workspace([api, web], real=True)
    commit('fixture before init')
    run(binary, 'init')
    for suite, folder in zip(config()['suite'], [api, web]):
        check_suite(suite, folder, True)
    commit('chore: generated init')
    git('checkout', '-qb', 'feature/item167')
    stub = f'{api}/src/value.ts'
    test = f'{api}/src/new.test.ts'
    put(stub, 'export const value = 0;\n')
    put(test, '''import {it, expect} from "vitest";
import {value} from "./value";
it("opens a cycle", () => expect(value).toBe(1));
''')
    red = run(binary, 'red')
    [lock] = list(Path('.shipcraft/locks').glob('*.json'))
    data = json.loads(lock.read_text())
    equal('file selected under the suite with a root-relative case id',
          data['failing_at_red'], [f'api:{test}::opens a cycle'])
    equal('RED controls', data['controls'], [])
    equal('root config, setup and new test in lock', set(data['files']) & {'vitest.config.mts', 'setupTests.ts', test},
          {'vitest.config.mts', 'setupTests.ts', test})
    equal('RED addon notice', [line for line in output(red).splitlines()
                               if line.startswith('shipcraft: red also locked what vitest reads beside the tests:')],
          ['shipcraft: red also locked what vitest reads beside the tests: setupTests.ts, vitest.config.mts'])
    commit('test: lock real item167 fixture')
    put(stub, 'export const value = 1;\n')
    commit('feat: implement fixture value')
    equal('GREEN hook closed real fixture lock', json.loads(lock.read_text())['state'], 'closed')
elif case == 'real-control':
    root = workspace([api, web], real=True)
    listed = run('npx', *vitest, 'list', '--filesOnly', '--json')
    equal('real nameless workspace list', sorted((Path(r['file']).resolve(), r.get('projectName') or '')
          for r in json.loads(listed.stdout)), [(root / api / 'src/a.test.ts', ''), (root / web / 'src/a.test.ts', '')])
    report = work / 'real-control.xml'
    run('npx', *vitest, 'run', f'./{api}/', *reporters, junit_option + str(report))
    import xml.etree.ElementTree as ET
    equal('root setup runs for exactly the api file', [(n.get('classname'), n.get('name')) for n in
          ET.parse(report).iter('testcase')], [(f'{api}/src/a.test.ts', 'reads root setup')])
elif case == 'real-own-config':
    root = workspace([api, web], real=True)
    put(f'{api}/vitest.config.ts', '''export default {
  test: { maxWorkers: 1, minWorkers: 1, setupFiles: ["./apiSetup.ts"] }
};
''')
    put(f'{api}/apiSetup.ts', 'process.env.ITEM167_SETUP = "from api";\n')
    test = Path(api, 'src/a.test.ts')
    put(test, test.read_text().replace('reads root setup', 'reads api setup').replace('from root', 'from api'))
    put(f'{web}/vite.config.ts', 'export default {};\n')
    put(f'{web}/src/a.test.ts', '''import {it, expect} from "vitest";
if (process.env.ITEM167_SETUP !== "from root") throw new Error("missing root setup before collection");
it("reads root setup", () => expect(process.env.ITEM167_SETUP).toBe("from root"));
''')
    commit('fixture before init')
    base = git('rev-parse', 'HEAD')

    calls = work / 'real-npx.jsonl'
    wrapper = work / 'real-tools/npx'
    real_npx = shutil.which('npx')
    assert real_npx is not None
    put(wrapper, '#!' + sys.executable + '\n' + f'''import json, os, sys
with open({str(calls)!r}, 'a') as trace:
    trace.write(json.dumps([os.getcwd(), sys.argv[1:]]) + '\\n')
os.execv({real_npx!r}, [{real_npx!r}, *sys.argv[1:]])
''', 0o755)
    env = dict(os.environ, PATH=str(wrapper.parent) + os.pathsep + os.environ['PATH'])
    initialized = run(binary, 'init', env=env)
    commit('chore: generated init')
    ci = run(binary, 'ci', '--base', base, code=None)
    row = [row for row in run_rows() if row['layer'] == 'ci'][-1]
    equal(f'CI keeps API working and runs web from root (last CI row: {row})', (ci.returncode, row['result']),
          (0, 'passed'))
    api_suite, web_suite = config()['suite']
    check_suite(api_suite, api, False)
    check_suite(web_suite, web, True)
    expected_calls = [
        (root, vitest + ['list', '--filesOnly', '--json']),
        (root / api, vitest + ['run', *reporters, str(root / api / 'src/a.test.ts')]),
        (root / web, vitest + ['run', *reporters, str(root / web / 'src/a.test.ts')]),
        (root, vitest + ['list', f'./{web}/', '--filesOnly', '--json']),
        (root, vitest + ['run', *reporters, str(root / web / 'src/a.test.ts')]),
    ]
    equal('real init calls API only inside and web inside before trying the root',
          [(Path(cwd), [arg for arg in args if not arg.startswith(junit_option)])
           for cwd, args in map(json.loads, calls.read_text().splitlines())], expected_calls)
    lines = initialized.stdout.decode().splitlines()
    equal('real proof announcement', [line for line in lines if line.startswith('shipcraft: trying up to ')],
          ['shipcraft: trying up to 3 test files of each of 2 suite(s) before saying ready; this can take a minute'])
    equal('real suite notices', [line for line in lines if line.startswith('shipcraft: suite ')], [
        'shipcraft: suite api runs inside its package: its vitest project name is not one shipcraft writes in a command',
        'shipcraft: suite web runs from the repository root on ./packages/web/, so the root vitest config applies and its own vite config does not',
    ])
elif case == 'real-shared-folder':
    root = workspace([api, web], real=True)
    put('old/packages/api/src/extra.test.ts', Path(api, 'src/a.test.ts').read_text())
    listed = run('npx', *vitest, 'list', f'./{api}/', '--filesOnly', '--json')
    equal('real Vitest folder filter collides with an older tree', {Path(r['file']).resolve()
          for r in json.loads(listed.stdout)}, {root / api / 'src/a.test.ts', root / 'old/packages/api/src/extra.test.ts'})
    result = run(binary, 'init')
    for suite, folder in zip(config()['suite'], [api, web]):
        check_suite(suite, folder, folder == web)
    line = 'shipcraft: suite api runs no test: run `npx --no -- vitest run` in packages/api to see why'
    equal('real collision falls back inside and reports no test', line in output(result), True)
elif case == 'docs':
    repo = Path(os.environ['ACEITE']).parent
    spec = (repo / 'docs/spec.md').read_text()
    lines = spec.splitlines()
    link = next((i for i, line in enumerate(lines) if '(spec/item-71.md)' in line), -2)
    equal('item 167 link directly after item 71', '(spec/item-167.md)' in lines[link + 1], True)
    readme = (repo / 'README.md').read_text()
    phrase = '(`shipcraft: ready. Commit …`, or, when a suite it tried runs no test, `shipcraft: not ready` and the suites to fix first)'
    equal('README not-ready wording appears verbatim', phrase in readme, True)
    version = run(binary, '--version').stdout.decode().split()[1]
    equal('section 11 version matches the release binary',
          re.findall(r'This contract is \*\*([\d.]+)\*\*', spec.split('## 11. Versioning', 1)[1]), [version])
else:
    # The arm supplies expectations and the runner receives only its input script.
    folders, jest = [api], []
    parent = ''
    checks = project = blocked = kept = late_write = False
    root_answer, file_lists, reports, extras = None, {}, {}, {}
    extra_paths, expected_sample = [], None
    steps, converts, notes, no_tests, own_vite = [], [], {}, [], []
    action = None
    normal_green = ('pass', 0)
    red_test = ('failure', 1)
    empty_report = ('empty', 0)
    not_runnable = '`vitest list` printed no file list'
    if case == 'commands':
        steps = [('list', api), ('root', api)]
        converts = [api]
        reports = {('root', api): ('skipped', 23)}
    elif case == 'order':
        folders = [api, web]
        steps = [('list', api), ('root', api), ('inside', api), ('list', web), ('root', web)]
        reports = {('root', api): red_test, ('inside', api): normal_green, ('root', web): normal_green}
        converts = [web]
    elif case == 'sample':
        extras = {api: ["z.test.ts", "c 'quote.test.ts", 'B space.test.ts', 'd.test.ts', 'A-alias.test.ts']}
        steps = [('list', api), ('root', api)]
        converts = [api]
        reports = {('root', api): normal_green}
        action = 'sample-alias'
    elif case == 'sample-overlap':
        extra_paths = ['src/d.test.ts', 'src/b.test.ts', 'src/c.test.ts', 'src/a.test.tsx', 'lib/src/B.test.ts']
        expected_sample = ['lib/src/B.test.ts', 'src/a.test.tsx', 'src/c.test.ts']
        steps = [('list', api), ('root', api)]
        reports = {('root', api): normal_green}
        converts = [api]
    elif case == 'named-control':
        folders = [api, web]
        action = 'named-ci'
        reports = {('ci', api): normal_green, ('ci', web): normal_green}
    elif case == 'outside-name':
        root_answer = [(api, None), ('outside-package', 'outside')]
    elif case == 'skip-ineligible':
        folders, jest = [api, 'packages/jest', web], ['packages/jest']
        root_answer = [(api, ''), ('packages/jest', None), ('packages/web-other', None)]
        action = 'unlisted-own-config'
        steps = [('list', api), ('root', api)]
        reports = {('root', api): normal_green}
        converts = [api]
    elif case == 'near-config':
        folders = ['deep/workspaces/sibling', 'opt/team/web', api, 'packages/dir']
        action = 'nearer'
        sibling, web_with_lookalike, _, config_directory = folders
        steps = [('inside', sibling), ('list', web_with_lookalike), ('root', web_with_lookalike),
                 ('inside', api), ('inside', config_directory)]
        reports = {('inside', sibling): empty_report, ('root', web_with_lookalike): normal_green,
                   ('inside', api): red_test, ('inside', config_directory): normal_green}
        converts = ['opt/team/web']
        no_tests = [sibling]
    elif case == 'own-vitest-no-test':
        folders = ['components/direct', api]
        action = 'own-vitest-fixtures'
        steps = [('inside', folder) for folder in folders]
        reports = {('inside', folders[0]): ('load', 1), ('inside', api): ('no-tests', 1)}
        no_tests = folders[:]
    elif case == 'own-vite-table':
        folders = ['packages/' + name for name in ('a-red', 'b-unknown', 'c-converts', 'd-no-test', 'e-root-unknown')]
        a, b, c, d, e = folders
        own_vite = folders[:]
        steps = [('inside', a), ('inside', b)] + [
            (step, folder) for folder in (c, d, e) for step in ('inside', 'list', 'root')]
        reports = {('inside', a): red_test, ('inside', b): ('signal', 0),
                   ('inside', c): empty_report, ('root', c): normal_green,
                   ('inside', d): empty_report, ('root', d): red_test,
                   ('inside', e): empty_report, ('root', e): ('signal', 0)}
        converts = [c]
        no_tests = [d]
        notes = {b: 'was stopped by signal 15', e: 'was stopped by signal 15'}
    elif case == 'canonical-list':
        action = 'canonical-alias'
        steps = [('list', api), ('root', api)]
        reports = {('root', api): normal_green}
        converts = [api]
    elif case == 'list-mismatch':
        folders = [api, web]
        file_lists = {api: [], web: [(web, None), ('old/packages/web', None)]}
        steps = [('list', api), ('inside', api), ('list', web), ('inside', web)]
        reports = {('inside', api): normal_green, ('inside', web): red_test}
    elif case == 'red-green':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): ('failure', 0), ('inside', api): ('pass', 23)}
    elif case == 'red-red':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): red_test, ('inside', api): red_test}
        converts = [api]
    elif case == 'red-no-test':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): red_test, ('inside', api): ('bad-xml', 0)}
        converts = [api]
    elif case == 'red-unknown':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): red_test, ('inside', api): ('signal', 0)}
        converts = [api]
    elif case == 'no-test-green':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): empty_report, ('inside', api): normal_green}
    elif case == 'barred-red':
        file_lists = {api: [(api, None), ('old/packages/api', None)]}
        steps = [('list', api), ('inside', api)]
        reports = {('inside', api): red_test}
    elif case == 'no-test-shapes':
        labels = ['a-load', 'b-file', 'c-empty', 'd-missing', 'e-unhandled', 'f-group']
        folders = ['packages/' + label for label in labels]
        steps = [(step, folder) for folder in folders for step in ('list', 'root', 'inside')]
        shapes = ['load', 'no-tests', 'empty', 'missing', 'unhandled', 'group']
        reports = {(step, folder): (shape, 1) for folder, shape in zip(folders, shapes)
                   for step in ('root', 'inside')}
        no_tests = folders[:]
    elif case == 'report-boundaries':
        folders = [api, 'packages/middle', web]
        steps = [('list', api), ('root', api), ('inside', api),
                 ('list', 'packages/middle'), ('root', 'packages/middle'),
                 ('list', web), ('root', web), ('inside', web)]
        reports = {('root', api): ('pass-and-load', 1), ('inside', api): empty_report,
                   ('root', 'packages/middle'): ('skipped', 0), ('root', web): ('template-load', 1),
                   ('inside', web): red_test}
        converts = [api, 'packages/middle']
    elif case == 'folder-list-unknown':
        steps = [('list', api)]
        file_lists = {api: {'raw': '[{"file":"relative.test.ts"}]', 'code': 17}}
        notes = {api: '`vitest list` exited 17'}
    elif case == 'folder-list-invalid':
        steps = [('list', api)]
        file_lists = {api: {'raw': 'mixed-relative', 'code': 0}}
        notes = {api: not_runnable}
    elif case == 'folder-list-no-start':
        action = 'remove-npx-after-probe'
        notes = {api: 'could not start'}
    elif case == 'signal':
        middle = 'packages/middle'
        folders = [api, middle, web]
        file_lists = {middle: {'signal': True}}
        steps = [('list', api), ('root', api), ('list', middle), ('list', web), ('root', web), ('inside', web)]
        reports = {('root', api): ('signal', 0), ('root', web): empty_report, ('inside', web): ('signal', 0)}
        notes = {folder: 'was stopped by signal 15' for folder in folders}
    elif case == 'timeout':
        folders = [api, web]
        steps = [('list', api), ('root', api)]
        reports = {('root', api): ('timeout', 0)}
        notes = {f: 'a command passed its 60 s' for f in folders}
        action = 'timeout-locks'
    elif case == 'pipe-exit':
        steps = [('list', api), ('root', api)]
        file_lists = {api: {'child': True}}
        reports = {('root', api): ('pipe-exit', 0)}
        converts = [api]
        action = 'pipe-locks'
    elif case == 'barred-names':
        folders = ['packages/api[', 'packages/control\tname', 'packages/pytest-reporter']
        steps = [('inside', f) for f in folders]
        reports = {('inside', folders[0]): normal_green, ('inside', folders[1]): empty_report,
                   ('inside', folders[2]): red_test}
        no_tests = [folders[1]]
    elif case == 'space':
        folders, checks = ['packages/api space'], True
        folder = folders[0]
        steps = [('list', folder), ('root', folder)]
        reports = {('root', folder): normal_green}
        converts = folders[:]
    elif case == 'parent-folder':
        parent = 'above/packages/api'
        steps = [('list', api), ('root', api)]
        reports = {('root', api): normal_green}
        converts = [api]
    elif case == 'not-ready-one':
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): ('load', 1), ('inside', api): ('missing', 1)}
        no_tests = [api]
        late_write = True
    elif case == 'not-ready-two':
        folders, project = [api, web], True
        steps = [(step, folder) for folder in folders for step in ('list', 'root', 'inside')]
        reports = {('root', api): ('load', 1), ('root', web): empty_report,
                   ('inside', api): ('unhandled', 1), ('inside', web): ('no-tests', 1)}
        no_tests = folders[:]
        action = 'rerun'
    elif case == 'kept-control':
        kept = True
        root_answer = [(api, 'api')]
    elif case == 'rollback':
        blocked = True
        steps = [('list', api), ('root', api), ('inside', api)]
        reports = {('root', api): empty_report, ('inside', api): ('side-effect', 1)}
        no_tests = [api]
    elif case == 'check-fails':
        checks = True
        steps = [('list', api), ('root', api)]
        reports = {('root', api): normal_green}
        converts = [api]
        action = 'ci-check'
    else:
        raise AssertionError(f'expected an exact dispatch arm, got {case!r}')

    root = workspace(folders, parent=parent, checks=checks, jest=jest, install=project)
    temp = work / 'reports'
    temp.mkdir()
    stdio = work / 'init.stdout'
    records = work / 'calls.jsonl'
    plan_file = work / 'plan.json'
    tools = work / 'tools'
    env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ['PATH'], TMPDIR=str(temp),
               CASE167_PLAN=str(plan_file), CASE167_RECORD=str(records), CASE167_STDOUT=str(stdio),
               CASE167_CUSTOM='inherited value', SHIPCRAFT_CASES='caller cases',
               SHIPCRAFT_FILES='caller files', SHIPCRAFT_STEP='caller step', CI='caller CI')
    put(tools / 'npx', '#!' + sys.executable + '\n' + r'''
import fcntl, json, os, signal, subprocess, sys, time
import xml.etree.ElementTree as ET
from pathlib import Path
plan = json.loads(Path(os.environ['CASE167_PLAN']).read_text())
args = sys.argv[1:]
cwd = Path.cwd().resolve()
root = Path(plan['root'])
reporter = '--outputFile.junit='
junit = next((part[len(reporter):] for part in args if part.startswith(reporter)), None)
package = str(cwd.relative_to(root))
target = package
kind = 'unexpected'
if args == ['--no', '--', 'vitest', 'list', '--filesOnly', '--json']:
    kind = 'probe'
elif len(args) == 7 and args[:4] == ['--no', '--', 'vitest', 'list']:
    kind, target = 'list', args[4][2:-1]
elif args[:4] == ['--no', '--', 'vitest', 'run'] and junit:
    paths = args[args.index(reporter + junit) + 1:]
    if paths:
        kind = 'root' if cwd == root else 'inside'
        target = next((f for f in plan['folders'] if any(
            Path(p).resolve().is_relative_to(root / f) for p in paths)), package)
    else:
        kind = 'ci'
        target = 'packages/web' if '--project=web' in args else 'packages/api'
elif args == ['--no', '--', 'tsc', '--noEmit']:
    kind = 'check'
row = dict(kind=kind, args=args, cwd=str(cwd), pid=os.getpid(), group=os.getpgrp(),
           stdin=sys.stdin.buffer.read().hex(), existed=Path(junit).exists() if junit else None,
           junit=junit, env={key: os.environ.get(key) for key in
           ('SHIPCRAFT_CASES', 'SHIPCRAFT_FILES', 'SHIPCRAFT_STEP', 'CI', 'CASE167_CUSTOM')},
           announcement='trying up to 3 test files' in Path(os.environ['CASE167_STDOUT']).read_text(),
           written=[p for p in ('.shipcraft.toml', '.shipcraft', 'AGENTS.md', 'CLAUDE.md') if (root/p).exists()])
with open(os.environ['CASE167_RECORD'], 'a') as stream:
    stream.write(json.dumps(row) + '\n')

def hold(path):
    file = open(path, 'w')
    fcntl.flock(file, fcntl.LOCK_EX)
    return file

def descendant(marker, duration=12):
    path = Path(os.environ['CASE167_RECORD']).with_name(marker)
    child = subprocess.Popen([sys.executable, '-c',
        'import fcntl,sys,time; f=open(sys.argv[1],"w"); fcntl.flock(f,fcntl.LOCK_EX); '
        'f.write("held"); f.flush(); time.sleep(float(sys.argv[2])); f.write(" exited"); f.flush()',
        str(path), str(duration)])
    for _ in range(300):
        if path.exists() and path.read_text() == 'held':
            return
        time.sleep(.01)
    raise RuntimeError(f'expected child {child.pid} to hold {path}')

if kind == 'probe':
    print(plan['answer'])
    if plan['remove_npx']:
        Path(__file__).unlink()
elif kind == 'list':
    response = plan['lists'].get(target, {})
    if response.get('child'):
        descendant('list-child')
    print(response.get('raw', json.dumps(plan['entries'][target])), flush=True)
    if response.get('signal'):
        os.kill(os.getpid(), signal.SIGTERM)
    sys.exit(response.get('code', 0))
elif kind in ('root', 'inside', 'ci'):
    shape, code = plan['reports'].get(kind + ':' + target, ('missing', 91))
    print('TRY STDOUT 167', flush=True)
    print('TRY STDERR 167', file=sys.stderr, flush=True)
    path = (root / target / 'src/a.test.ts').relative_to(cwd).as_posix()
    cases = [('reads root setup', path, None, '')]
    if shape == 'skipped':
        cases = [('skipped example', path, 'skipped', '')]
    elif shape == 'failure':
        cases = [('actual failing assertion', path, 'failure', 'expected 0 to be 1')]
    elif shape in ('load', 'no-tests', 'template-load'):
        message = 'No test found in suite' if shape == 'no-tests' else 'Failed to load url ./setupTests.ts'
        cases = [(path, 'template classname' if shape == 'template-load' else path, 'failure', message)]
    elif shape == 'pass-and-load':
        cases.append((path, path, 'failure', 'Failed to load url ./setupTests.ts'))
    elif shape == 'unhandled':
        cases = [('Uncaught Exception', 'vitest unhandled errors', 'error', 'unhandled error')]
    elif shape == 'group':
        cases = [('suite group', path, 'failure', 'beforeAll failed'),
                 ('suite group > descendant', path, 'skipped', '')]
    elif shape == 'empty':
        cases = []
    if shape not in ('missing', 'bad-xml', 'side-effect'):
        failed = sum(c[2] == 'failure' for c in cases)
        errors = sum(c[2] == 'error' for c in cases)
        skipped = sum(c[2] == 'skipped' for c in cases)
        counts = dict(tests=str(len(cases)), failures=str(failed), errors=str(errors))
        suites = ET.Element('testsuites', name='vitest tests', **counts, time='0.159')
        suite = ET.SubElement(suites, 'testsuite', name=path, **counts, skipped=str(skipped), time='0')
        for name, classname, tag, message in cases:
            node = ET.SubElement(suite, 'testcase', classname=classname, name=name, time='0')
            if tag == 'skipped':
                ET.SubElement(node, tag)
            elif tag:
                ET.SubElement(node, tag, message=message, type='Error').text = message
        ET.ElementTree(suites).write(junit, encoding='utf-8', xml_declaration=True)
    if shape == 'bad-xml':
        Path(junit).write_text('<broken')
    elif shape == 'side-effect':
        (root / 'runner-side-effect').write_text('kept across rollback')
    elif shape == 'signal':
        os.killpg(os.getpgrp(), signal.SIGTERM)
    elif shape == 'timeout':
        parent_lock = hold(Path(os.environ['CASE167_RECORD']).with_name('try-parent'))
        descendant('try-child', 100)
        time.sleep(100)
    elif shape == 'pipe-exit':
        descendant('try-child')
    sys.exit(code)
elif kind == 'check':
    print('CI check failed167', file=sys.stderr)
    sys.exit(23)
else:
    sys.exit(f'expected an npx/ vitest or tsc call, got {args!r}')
''', 0o755)

    def entry(folder, name=None):
        return dict(file=str(root / folder / 'src/a.test.ts'), projectName=name)

    entries = {folder: [entry(folder)] for folder in folders}
    sample_paths = {folder: [str(root / folder / 'src/a.test.ts')] for folder in folders}
    for name in extra_paths:
        path = root / api / name
        put(path, '// sample-only fixture\n')
        entries[api].append(dict(file=str(path)))
    if expected_sample is not None:
        sample_paths[api] = [str(root / api / name) for name in expected_sample]
    if action == 'sample-alias':
        for name in extras[api]:
            path = Path(api, 'src', name)
            if name == 'A-alias.test.ts':
                path.symlink_to('a.test.ts')
            else:
                put(path, '// sample-only fixture\n')
            entries[api].insert(0, dict(file=str(root / path)))
        sample_paths[api] = [str(root / api / 'src' / name) for name in
                             ('A-alias.test.ts', 'B space.test.ts', "c 'quote.test.ts")]
    elif action == 'canonical-alias':
        (work / 'api-alias').symlink_to(root / api, target_is_directory=True)
        alias = str(work / 'api-alias/src/a.test.ts')
        entries[api] = [{'file': alias, 'projectName': 7}]
        file_lists[api] = [(api, 'irrelevant folder-list projectName'), (api, None)]
        sample_paths[api] = [alias]
    elif action == 'named-ci':
        root_answer = [(api, 'api'), (web, 'web'), ('outside-package', 'outside')]
    elif action == 'nearer':
        Path(api, 'vitest.projects.cts').symlink_to('missing-config')
        Path('packages/dir/vite.config.cjs').mkdir()
        put('deep/vitest.workspace.json', '{}')
        put('deep/workspaces/sibling/vite.config.ts', 'export default {};')
        put('opt/team/web/vitest.config.tsx', 'export default {};')
    elif action == 'unlisted-own-config':
        put(f'{web}/vitest.config.ts', 'export default {};')
    elif action == 'own-vitest-fixtures':
        put(f'{folders[0]}/vitest.config.ts', 'export default {};')
        put('packages/vitest.config.ts', 'export default {};')
    elif action == 'remove-npx-after-probe':
        # Keep the shell and item 71's support tools available, but leave no fallback npx.
        for tool in ('sh', 'git', 'codex', 'claude'):
            executable = shutil.which(tool)
            assert executable is not None, tool
            (tools / tool).symlink_to(executable)
        env['PATH'] = str(tools)
    for folder in own_vite:
        put(f'{folder}/vite.config.ts', 'export default {};')
    if action == 'ci-check':
        commit('fixture before check')
        base = git('rev-parse', 'HEAD')
    answer = [entry(f, n) for f, n in root_answer] if root_answer is not None else [
        item for values in entries.values() for item in values]
    payload = {}
    for folder, response in file_lists.items():
        if isinstance(response, list):
            raw = json.dumps([entry(f, name) for f, name in response], indent=2)
            payload[folder] = {'raw': raw.replace('\n', '\r\n').replace('/', r'\/')}
        else:
            payload[folder] = response
            if response.get('raw') == 'mixed-relative':
                response['raw'] = json.dumps(entries[folder] + [{'file': 'relative.test.ts'}])
    put(plan_file, json.dumps(dict(root=str(root), folders=folders, answer=json.dumps(answer),
                                   lists=payload, entries=entries,
                                   remove_npx=action == 'remove-npx-after-probe',
                                   reports={k + ':' + f: v for (k, f), v in reports.items()})))
    if project:
        local = root / 'node_modules/shipcraft/bin/shipcraft'
        local.parent.mkdir(parents=True)
        shutil.copy2(binary, local)
        link = root / 'node_modules/.bin/shipcraft'
        link.parent.mkdir()
        link.symlink_to('../shipcraft/bin/shipcraft')
        command = str(link)
    else:
        command = binary
    preserved = b'# kept fixture 167\r\nlang="node"\r\ntest_command="false {junit}"\r\ntest_globs=["**/*.test.ts"]\r\n'
    if kept:
        put('.shipcraft.toml', preserved)
    if blocked:
        put('.shipcraft', 'write blocker167')
    if late_write:
        Path('CLAUDE.md').mkdir()
    put('.git/shipcraft/sentinel167', 'unchanged')
    before_log = run_rows()
    started = time.monotonic()
    initialized = run(command, 'init', env=env, code=2 if blocked else 0, stdout_path=stdio)
    elapsed = time.monotonic() - started
    lines = initialized.stdout.decode().splitlines()
    observed = [json.loads(line) for line in records.read_text().splitlines()] if records.exists() else []
    equal('init preserves run rows and sentinel', (run_rows(), Path('.git/shipcraft/sentinel167').read_text()),
          (before_log, 'unchanged'))
    probe_args = vitest + ['list', '--filesOnly', '--json']
    expected_calls = [] if kept else [('probe', str(root), probe_args)]
    for kind, folder in steps:
        selector = f'./{folder}/'
        location = root / folder if kind == 'inside' else root
        args = (vitest + ['list', selector, '--filesOnly', '--json'] if kind == 'list' else
                vitest + ['run', *reporters, junit_option + '<report>', *sample_paths[folder]])
        expected_calls.append((kind, str(location), args))
    if observed:
        first = observed[0]
        equal('item 71 root probe stdin and isolated group',
              (first['stdin'], first['group']), ('', first['pid']))
    if action == 'remove-npx-after-probe':
        equal('probe ran before npx disappeared from the isolated PATH',
              (len(observed), shutil.which('npx', path=env['PATH'])), (1, None))
    equal('ordered npx calls by verb, cwd and argv', [
          (r['kind'], r['cwd'], [junit_option + '<report>' if arg.startswith(junit_option) else arg for arg in r['args']])
          for r in observed], expected_calls)
    for row in observed[1:]:
        equal(f'{row["kind"]} announced before spawn', row['announcement'], True)
        equal(f'{row["kind"]} cwd observed before config or onboarding writes', row['written'],
              ['.shipcraft'] if blocked else (['CLAUDE.md'] if late_write else []))
        equal(f'{row["kind"]} env and stdin', (row['env'], row['stdin']),
              (dict(SHIPCRAFT_CASES=None, SHIPCRAFT_FILES=None, SHIPCRAFT_STEP=None,
                    CI='1', CASE167_CUSTOM='inherited value'), ''))
        equal(f'{row["kind"]} is in its own process group', row['group'] != os.getpgrp(), True)
    groups = [r['group'] for r in observed]
    equal('one process group per command', len(set(groups)), len(groups))
    paths = [r['junit'] for r in observed if r['junit']]
    equal('try report parent, freshness and initial nonexistence',
          (set(Path(p).resolve().parent for p in paths), len(set(paths)), [r['existed'] for r in observed if r['junit']]),
          ({temp} if paths else set(), len(paths), [False] * len(paths)))
    equal('no leftover try reports in TMPDIR', list(temp.iterdir()), [])
    for marker in ('TRY STDOUT 167', 'TRY STDERR 167'):
        equal(f'{marker} discarded', marker in output(initialized), False)
    if action in ('timeout-locks', 'pipe-locks'):
        markers = ['try-parent', 'try-child'] if action == 'timeout-locks' else ['list-child', 'try-child']
        for marker in markers:
            path = work / marker
            equal(f'{marker} started before termination', path.exists(), True)
            with path.open('r+') as stream:
                for _ in range(100):
                    try:
                        fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        break
                    except BlockingIOError:
                        time.sleep(.02)
                else:
                    raise AssertionError(f'expected group cleanup to release {marker}, got a live lock holder')
            if marker != 'try-parent':
                equal(f'{marker} killed before natural exit', path.read_text(), 'held')
        equal('elapsed init seconds in expected deadline window',
              55 <= elapsed < 90 if action == 'timeout-locks' else elapsed < 55, True)

    announcements = [line for line in lines if line.startswith('shipcraft: trying up to ')]
    targets = sorted({f for _, f in steps} | set(notes))
    equal('announced eligible suite count', announcements,
          [f'shipcraft: trying up to 3 test files of each of {len(targets)} suite(s) before saying ready; this can take a minute']
          if targets else [])
    if blocked:
        equal('failed core write leaves blocker and try side effect',
              (Path('.shipcraft').read_text(), Path('runner-side-effect').read_text()),
              ('write blocker167', 'kept across rollback'))
        equal('rollback removes install files and omits closing guidance',
              ([p for p in ('.shipcraft.toml', 'AGENTS.md', 'CLAUDE.md', '.git/hooks/commit-msg',
                            '.git/hooks/post-commit') if Path(p).exists()],
               any(line.startswith(('shipcraft: ready.', 'shipcraft: not ready:')) for line in lines)), ([], False))
    elif kept:
        equal('second init retained original bytes', Path('.shipcraft.toml').read_bytes(), preserved)
        equal('kept config notice and ready guidance', ('already exists, kept' in output(initialized),
              any(line.startswith('shipcraft: ready. Commit ') for line in lines)), (True, True))
        again = run(command, 'init', env=env)
        equal('repeat init preserves the seeded file, runs no probe, and says ready',
              (Path('.shipcraft.toml').read_bytes(), records.exists(),
               any(line.startswith('shipcraft: ready. Commit ') for line in output(again).splitlines())),
              (preserved, False, True))
    else:
        suites = config()['suite']
        equal('suite order and names', [s['name'] for s in suites], [Path(f).name for f in folders])
        judgments = []
        for suite, folder in zip(suites, folders):
            name = notice_text(suite['name'])
            shown_folder = notice_text(folder)
            if folder in jest:
                equal('ineligible Jest suite root and runner',
                      (suite['root'], 'jest' in shlex.split(suite['command'])), (folder, True))
                continue
            if action == 'named-ci':
                equal(f'named {name} still uses item 71 project selector',
                      (suite['root'], shlex.split(suite['command'])[5]), ('.', f'--project={name}'))
                judgments.append(f'shipcraft: suite {name} runs from the repository root with --project={name}, so the root vitest config applies')
                continue
            check_suite(suite, folder, folder in converts, check=checks)
            if folder in converts:
                suffix = ' and its own vite config does not' if folder in own_vite else ''
                judgments.append(f'shipcraft: suite {name} runs from the repository root on ./{shown_folder}/, so the root vitest config applies{suffix}')
            else:
                why = ('vitest listed none of its files' if root_answer is not None and
                       folder not in {f for f, _ in root_answer} else
                       'its vitest project name is not one shipcraft writes in a command')
                judgments.append(f'shipcraft: suite {name} runs inside its package: {why}')
                if folder in notes:
                    judgments.append(f'shipcraft: suite {name} was not tried: {notes[folder]}')
                if folder in no_tests:
                    judgments.append(f'shipcraft: suite {name} runs no test: run `npx --no -- vitest run` in {shown_folder} to see why')
        header = f'shipcraft: workspace node with {len(folders)} suite(s)'
        equal('workspace header', header in lines, True)
        at = lines.index(header)
        if targets:
            equal('announcement directly before workspace line', lines[at-1:at], announcements)
        equal('suite lines in place', lines[at+1:at+1+len(judgments)], judgments)
        equal('no extra suite verdict lines', [line for line in lines if line.startswith('shipcraft: suite ')], judgments)

        written = ['.shipcraft.toml', 'AGENTS.md', 'CLAUDE.md', '.shipcraft/briefs/red.md', '.shipcraft/briefs/green.md']
        if late_write:
            written.remove('CLAUDE.md')
        equal('onboarding and hook files still written', [p for p in written + ['.shipcraft/locks/.gitkeep',
              '.git/hooks/commit-msg', '.git/hooks/post-commit'] if not Path(p).is_file()], [])
        if project:
            written += ['package.json', 'package-lock.json']
        listing = ', '.join(written) + ' and .shipcraft/locks/'
        invocation = 'npx -- shipcraft' if project else 'shipcraft'
        if no_tests:
            names = ', '.join(notice_text(Path(f).name) for f in no_tests)
            closing = [f'shipcraft: not ready: {len(no_tests)} suite(s) run no test: {names}. In .shipcraft.toml, set the root and command that run them, or fix what vitest reports;',
                       f'shipcraft: then commit {listing}, write the failing test and stub, and run `{invocation} red`.']
        else:
            closing = [f'shipcraft: ready. Commit {listing};',
                       f'shipcraft: then write the failing test and stub, and run `{invocation} red`.']
        equal('closing lines immediately before CI guidance', lines[-3:-1], closing)
        equal('only the required ready or not ready line', [line for line in lines
              if line.startswith(('shipcraft: ready.', 'shipcraft: not ready:'))], closing[:1])
        if action == 'rerun':
            saved = Path('.shipcraft.toml').read_bytes()
            trace = records.read_bytes()
            again = run(command, 'init', env=env)
            equal('second init config and npx trace unchanged', (Path('.shipcraft.toml').read_bytes(), records.read_bytes()),
                  (saved, trace))
            equal('second init ready even after the first found no test',
                  any(line.startswith('shipcraft: ready. Commit ') for line in output(again).splitlines()), True)
        if action in ('named-ci', 'ci-check'):
            if action == 'named-ci':
                commit('chore: initialize named workspace', env)
                base = git('rev-parse', 'HEAD', env=env)
                put('change', 'change outside suites')
            commit('chore: record fixture head', env)
            ci = run(binary, 'ci', '--base', base, env=env, code=0 if action == 'named-ci' else 1)
            after = [json.loads(line) for line in records.read_text().splitlines()][len(observed):]
            row = [r for r in run_rows() if r['layer'] == 'ci'][-1]
            if action == 'named-ci':
                equal('named control runs the same fake reporter from root for both suites',
                      [(r['kind'], r['cwd'], r['args'][4]) for r in after],
                      [('ci', str(root), '--project=api'), ('ci', str(root), '--project=web')])
                equal('fake JUnit accepted by CI for named suites', row['result'], 'passed')
            else:
                equal('converted check failed in the package before any suite run',
                      [(r['kind'], r['cwd'], r['args']) for r in after],
                      [('check', str(root / api), ['--no', '--', 'tsc', '--noEmit'])])
                equal('CI preserves no-report and forwards package stderr',
                      (row['code'], 'CI check failed167' in ci.stderr.decode()), ('no-report', True))
PY167
  pass
}
