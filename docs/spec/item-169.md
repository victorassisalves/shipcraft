# A jest test file that does not load fails the suite (item 169)

Found while item 168 was built (2026-12-27). `jest-junit` leaves a test file that does not load out of its report. `shipcraft` judges a suite by its report, so the file does not exist for it: with a test file that requires a module that is not there, jest exits 1 and `shipcraft ci` ends `CI ok`, even when every test file of the suite is broken; `shipcraft red` says "the suite passed". pytest, vitest and gotestsum write such a file as a failing case. `jest-junit` does too when its option `reportTestSuiteErrors` is on, and an environment variable turns it on.

**A fix: 2.103.1.** `ci` approving a commit whose tests did not run breaks what `ci` promises, since jest's first command in 2.0.0: `red --fix --reported-at 2026-12-27T22:00-03:00 --fixes-release v2.0.0`.

**What jest writes** (measured 2026-12-28 with jest 29.7.0 and jest-junit 16.0.0, and jest 30 and jest-junit 17.0.0, the command `init` writes). For a file whose `require` fails, with a syntax error, that throws at its top level, with a failing top-level `expect`, or that holds no test:
- without the option: nothing, and exit 1;
- with `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true`: `<testsuite name="test/bad.test.js" errors="1" ...>` with two `<testcase classname="Test suite failed to run" name="test/bad.test.js" time="0">`, the first with an `<error>`, the second with a `<failure>`. `classname` is this fixed text whatever `JEST_JUNIT_CLASSNAME` says.
- A failing `beforeAll` and a file of skipped tests are written the same with and without it.
- A config jest cannot use (a setup file that does not exist) writes no report: `no-report`, as today.
- `jest-junit` reads the option from the reporter's options, then `package.json`, then the environment; the last one wins. The variable exists since 12.0.0. `JEST_JUNIT_OUTPUT_FILE`, which `init`'s command needs, exists since 12.1.0, so every suite with that command that reports at all knows the option.

1. **Every suite command gets the variable.** Each suite command `shipcraft` runs (the hook's, every run of `red`, `ci`'s: the ones that get `SHIPCRAFT_STEP`, item 165) starts with `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true` in its environment, whatever the suite's command, language or runner, since a command such as `npm test` does not say it runs jest. It replaces an inherited value. A value the command itself sets wins, as in any shell. No other command gets it from `shipcraft`: checks, `[build]`, `init`'s own runs, the reviewer, git and `gh` see what the caller's environment holds.
2. **What follows, with today's rules and texts.** The file is a case that failed, `Test suite failed to run::<path>` (with the suite's prefix, as any case):
   - `ci` with no open cycle refuses `suite-red`, and the row's `failed` holds the id once;
   - `red` refuses `error-before-assertions`, with the stub hint, as for a pytest module that does not import. It locks nothing, so no lock holds a case that disappears when the file loads.
3. **Item 168's text covers jest.** A fourth shape of load failure: a `<testcase>` whose `classname` is exactly `Test suite failed to run`, whose `name` is not empty, and that has an `<error>` or a `<failure>`. So when every file of a jest suite is like this, `ci` prints item 168's three lines. The other three shapes, and everything else in item 168, do not change.

**Measure and revert.**
- **Metric:** over the next 5 `suite-red` or `error-before-assertions` rows with a `Test suite failed to run::` case, 0 name a file that jest itself counts as passed.
- **Revert:** a release stops setting the variable. A project can do it at once by writing `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=false` in its suite's command.

**Known limits.**
- A project whose base already holds a jest file that does not load is refused by `ci` from this version until the file is fixed or removed. That is the defect showing, not a regression.
- `jest-junit` before 12 (with a command of the project's own) does not know the option: as today. So does another reporter that leaves the file out.
- A `jest-junit` reporter reads `false` in the command before `shipcraft`'s value: the project's choice.
- A custom jest runner that reports a file it skipped with no tests in it is written as a failure by `jest-junit`.
- A failed top-level `expect` gets item 168's text when every file is so: jest does not tell it apart, and no test ran.
- With an open cycle, `ci` does not judge the rest of the suite (item 168), so the file is refused once the cycle closes.
- In the hook, a RED's own file that stops loading refuses `case-missing`, as today: its cases are not in the report.

**Current behavior** on the paths this item touches, each marked keep or change:
- The environment of a suite command: the caller's, without `SHIPCRAFT_CASES`, `SHIPCRAFT_FILES` and `SHIPCRAFT_STEP` (then set as items 22 and 165 say), in the hook or on a copy without `GIT_DIR`, `GIT_INDEX_FILE` and `GIT_WORK_TREE` (item 57), with the caller's `TMPDIR`: keep. Change: the one variable of point 1.
- The verdict comes from the report, not from the runner's exit status, and a report with no case passes: keep.
- `ci`'s order, its other refusals, its row and its exit codes: keep. Change: the verdict where a jest file did not load.
- `red`: its build, its narrowed first run and the full run it falls back to when a case maps to no file (item 55; the new case maps to none, so a new file that does not load costs the second run it costs today), its checks, its second run, its lock, its order of refusals (`no-report`, `error-before-assertions`, `group-failed`): keep. Change: where the full run meets a jest file that does not load, also one the change did not touch, it refuses `error-before-assertions`; before, it locked the other cases or said the suite passed. A narrowed run leaves the other files out, so there an old broken file does not stop a RED: keep.
- The hook: the suites it runs, its jest exclusions, which failures block (only in a file that holds a RED case), its refusals: keep. The new case is in no locked file, so it blocks nothing.
- `init` and the command it writes for jest, its `.shipcraft.toml`, and what it tries: keep. No config changes.
- Standing effects a case may meet: a row in `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes; the lock `red` writes and `init`'s `.gitkeep`; the post-commit hook's own `chore(shipcraft): close lock <id>` commit; `red.log`, `hook.log` and `ci.log` under `shipcraft/output`; suites run in the tree when it is clean, on a copy (removed after) when it is dirty and there is no `[build]`; `[build]`'s output left in the tree: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **The version:** 2.103.1 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- **Must keep passing unchanged:** item 165 (`v1-165.*`, the step in each environment), item 22's environment cases (`v1-22.ambiente-red`, `ambiente-ci`, `ambiente-verifica`, `ambiente-build`), item 57 (the hook's git variables), item 168 (`v1-168.*`, the other shapes and today's text), item 97 (the row), items 140 and 155 (real jest and jest-junit in the battery: `v1-140.repro-*`), items 13, 22 and 55 (jest's exclusions and the map of cases to files), item 81, item 52 (group failures), `error-before-assertions`' own cases, items 116 to 119 (every file they cap stays at most 600 lines).
- `docs/spec.md`: the paragraph on `SHIPCRAFT_STEP` in section 6 gains the sentence of point 1 and a link to this item, section 11's version. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item169.sh`, ids `v1-169.<name>`. Real jest comes from the packages and cache item 140's cases use; the rest is a case-owned command. No commit skips or disables a hook, in fixtures too. About 14:
- **reproduction first**, `real-ci-one`: a healthy test file and one that requires a module that does not exist, base with the config: on main `ci` ends `CI ok`, exit 0; after, `suite-red`, today's three lines, `failed` `["Test suite failed to run::test/bad.test.js"]` and `failed_count` 1 (1);
- `real-ci-all`: every file is so: item 168's three lines (1);
- `real-red`: a new test file whose module does not exist: `error-before-assertions`, exit 1, the id in its first line, no lock written (1); then the stub, and `red` locks the test's own case and a GREEN closes it (control) (1);
- `real-hook-block` (control): a failing `beforeAll` in jest keeps today's refusal, with today's ids (1);
- the variable, from a command that records it: `true` in the hook, in `red`'s narrowed, full and second runs, and in `ci`, on a clean tree and on a copy (2); an inherited `false` is replaced in the suite, while a check and `[build]` still see `false`, and see nothing when nothing is inherited (1); `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=false` written in the command wins (control) (1);
- the shape, canned: `<error>` and `<failure>` occurrences of one file, either alone, in one and in two suites, one of them of another runner: item 168's text (1); not the shape, today's text: beside a passing case, `classname` `Test suite failed to run ` with a trailing space, an empty `name`, a passing or skipped case with that `classname` beside a real failure (1);
- a suite prefix in `[[suite]]`: `failed` holds `web:Test suite failed to run::test/bad.test.js` (1);
- docs: the link, the sentence, the version against the binary (static) (1).
