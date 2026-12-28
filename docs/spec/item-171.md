# `ci` refuses a suite that has test files and ran no test (item 171)

Found while item 168 was built (2026-12-27). A suite whose JUnit report holds no case passes: `shipcraft ci` ends `CI ok` with a failing test in the tree when the runner found none of the test files. pytest exits 5 and says "no tests ran", vitest exits 1 and says "No test files found", and `ci` approves both, since it judges the report alone.

**A fix, but not a patch: 2.105.0.** It adds a refusal code (`suite-empty`), and `ci` refuses a commit it used to approve. Since `ci`'s first version in 2.0.0: `red --fix --reported-at 2026-12-27T22:11-03:00 --fixes-release v2.0.0`.

**What the runners write** (measured 2026-12-28) when a test file is there and no test runs:

| Runner | How it happens | Runner's exit | Report | `ci` on 2.104.0 |
|---|---|---|---|---|
| vitest 3.2.7, 4.1.12, 5.1.2 | `include` matches no file | 1, or 0 with `passWithNoTests` | `<testsuites ... tests="0">`, no case | `CI ok` |
| vitest 1.6.1, 2.1.9 | the same | the same | none | `no-report` |
| pytest 9.2.0 | `python_files`, `testpaths` or `-m` leaves every test out | 5 | one `<testsuite>`, no case | `CI ok` |
| Go 1.27 with gotestsum | every test file has a build tag, or is in another module | 0 | one `<testsuite>` per package, no case | `CI ok` |
| jest 29 and 30 | `testMatch` matches no file, `--passWithNoTests` | 0 | `<testsuites ... tests="0">`, no case | `CI ok` |
| jest 29 and 30 | the same without `--passWithNoTests`, output in a pipe | 1 | none | `no-report` |

The exit status cannot decide: Go exits 0, and a project that has no test yet makes vitest and pytest exit non-zero. That project must keep passing, since it is what `init` leaves on a new repository.

1. **A suite that ran no test, though it has test files.** Both must hold:
   - the suite's own report, read as today, holds no `<testcase>` at any depth. A skipped case is a case;
   - at least one file of HEAD's tree is a test file of the suite: a regular file (mode `100644` or `100755`; not a link or a submodule) whose path the suite's globs match, as they match today, and whose name is a test's by item 59's rule (`test_*.py`, `*_test.py`, `*_test.go`, `*.test.<ext>` or `*.spec.<ext>` with item 59's JS and TS extensions). `init`'s globs also match `conftest.py`, `testdata/` and runner configs: those are not test files. HEAD's tree is read with git, also when the suites ran on a copy; when git cannot list it, `ci` fails as other failed git reads do, exit 2.
2. **`ci` refuses.** Where `ci` would end `CI ok` after running the suites, no cycle is open at HEAD, and at least one suite is like point 1, it refuses `suite-empty`, exit 1, on stderr:

   ```
   shipcraft refused: <n> suite(s) have test files and ran no test at HEAD: <list>
   Why: the runner found, selected or built none of those files, so nothing was tested, and a green CI would say it was
   Next: run the suite's command in its root and see why it runs no test: the runner's own config (vitest's include, pytest's testpaths, python_files or markers, Go's build tags), or <keys> in .shipcraft.toml; a suite with no test for CI to run leaves .shipcraft.toml<base><copy>
   ```

   - `<list>` is each such suite as `<name> (root <root>, <file>)`, in the config's order, cut after three as other refusals cut lists. `<name>` and `<root>` are shown as in item 168's list; `<file>` is the first of the suite's test files in byte order, its path from the repository's root, escaped the same way.
   - `<keys>` and `<copy>` are item 168's. `<base>` is empty, or, when the base's config judges the range, `; ci lets this pass in a range that changes .shipcraft.toml, so the fix can go in this one`.
   - `shipcraft red` is not named, so nothing is routed (item 146). The row's `code` is `suite-empty`, its `reason` the first line without `shipcraft refused: `, with no `failed` or `failed_count`. `report` counts it as it counts any refusal that is not `suite-red` (items 109 and 123).
   - A report that is not green refuses `suite-red` first, with today's texts, also when another suite is empty.
3. **A range that changes the config is not refused.** `ci` judges by the base's `.shipcraft.toml`, so a wrong `root` or `command` there would also refuse the change that fixes it. When the base's config judges the range and `.shipcraft.toml` at HEAD is not byte for byte the base's, `ci` passes as today, and prints on stdout, right before `shipcraft: CI ok.`'s line and any merge warning:

   ```
   shipcraft: warning: <n> suite(s) have test files and ran no test at HEAD: <list>; not refused, since this range changes .shipcraft.toml and the base's judged it
   ```

**Measure and revert.**
- **Metric:** over the next 5 `ci` rows with `suite-empty`, each is a suite whose tests should have run, or that should not be in the config.
- **Revert:** a release drops the check.

**Known limits.**
- A project whose base already has such a suite is refused by `ci` from this version. The ways out are the runner's config, or `.shipcraft.toml` in the same PR (point 3).
- A suite whose only test files are meant not to run in CI (Go files behind an `integration` tag, Playwright `*.spec.ts` files vitest leaves out, a Go file with benchmarks alone) is refused. Its tests do not run, so it does not belong in the config `ci` judges by.
- A command that picks tests by change (`vitest --changed`, `pytest --testmon`, a monorepo tool's "affected") and picks none is refused. `ci` runs the whole suite: such a command can tell `ci` apart by `SHIPCRAFT_STEP` (item 165).
- Test files with other names (Rust's `tests/*.rs`, `__tests__/x.js`, Django's `tests.py`, `--lang other`): an empty report passes, as today.
- Some tests ran and others were left out: not seen.
- With an open cycle at HEAD the rest of the suite is not judged (item 168). The hook and `red` do not change: on an empty report `red` refuses `red-already-passes` with `the suite passed (0 case(s))`.
- `suite_checks` and a docs-only PR run no suite, so nothing is judged (items 40 and 62).

**Current behavior** on the paths this item touches, each marked keep or change:
- `ci`'s order: configs, the first-install line, the range's commits, `suite_checks`, docs only, `build-dirty-tree`, the copy, `[build]`, the suites, `no-report`, the locks at HEAD (`case-missing`, `case-skipped`, `lock-not-closed` and the rest), `suite-red`, the merge warnings on the default branch, `CI ok`, item 44's line: keep. Change: `suite-empty` between `suite-red` and the merge warnings; point 3's warning in the same place.
- The verdict comes from the report, not from the runner's exit status; a report with no case passes when the suite has no test file: keep.
- `pr` with `ci = "local"` takes the child's verdict: it has pushed the branch and created or updated the PR; it frees its CI slot, publishes `shipcraft/ci` as failure, skips the review, posts the summary, ends with `PR #<n> is not ready: CI refused: <reason>`, records `ci-refused` and undoes nothing: keep.
- `init`, `red`, the hook, `close`, `status`, `merge`: keep.
- Temporary files, the copy and its removal, `ci.log` and its cut and full modes (item 149), exit codes: keep.
- Standing effects a case may meet: a row, best effort, in the common `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes, none when it closes nothing; `init`'s `.gitkeep`; `ci.log` under `shipcraft/output`; suites run in the tree when it is clean, on a copy when it is dirty and there is no `[build]`: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **Must keep passing unchanged:** item 168 (`v1-168.*`; `control-empty` has no file with a test's name, so it still passes), item 169 (`v1-169.*`), item 128 (`v1-128.ci-first`, `ci-pr`, `ci-suite-fails`), item 59 (its names and its warning), items 40 and 62, item 44, item 97 (the row), items 109 and 123, item 146, item 149, items 57 and 16a (the copy, the build), item 5 (merge warnings), item 164, item 167 (`init`'s tries), items 116 to 119 (every file they cap stays at most 600 lines).
- **The version:** 2.105.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- `docs/spec.md`: section 2's sentence on what `ci` refuses, a link to this item where item 168's is, and `suite-empty` in the codes table. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item171.sh`, ids `v1-171.<name>`. Real runners come from the packages and caches earlier items use, with no `check`; the rest is a case-owned command that writes canned JUnit. No commit skips or disables a hook, in fixtures too. About 18:
- **reproduction first**, `real-pytest`: top-level keys, on the base a failing `tests/test_a.py` and a `pytest.ini` whose `testpaths` is a folder without tests; the branch changes another file: on main `CI ok`, exit 0; after, exit 1, the three lines with `. (root ., tests/test_a.py)`, `test_command` and `<base>`, code `suite-empty`; then `pytest.ini` fixed on the branch gives `suite-red` (1);
- `real-vitest` (`include` elsewhere) and `real-go` (a build tag, runner exit 0) (2);
- `real-init-node`, `real-init-python`, `real-init-go` (controls): `init` on a project with no test, then `ci`: `CI ok` (3);
- `suites`: four empty suites and a healthy one: the config's order, cut after three, prefix-free names (1); `first-file`: the first in byte order, never `conftest.py`, a runner config, a link or an untracked file (1);
- `skipped` (control): one skipped case passes (1); `names` (control): only support files and `tests/a.rs` match the globs (1); `red-first`: one suite red, one empty: `suite-red` (1); `open` (control): an open cycle beside an empty suite passes (1);
- `config-change`: the base's suite has a wrong command, the branch fixes `.shipcraft.toml`: point 3's warning, then `CI ok`, exit 0, a passed row (1); `config-same`: the branch changes the file and changes it back: refused (1); `first-install`: the base has no config, HEAD's suite is empty: refused, no `<base>` (1);
- `dirty`: a dirty tree: `<copy>`, and the untracked test file is not counted (1); `pr`: `pr` ends not ready (1); `docs`: the version, the link, section 2 and the codes row (1).
