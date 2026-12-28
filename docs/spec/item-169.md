# A jest test file that does not load fails the suite (item 169)

Found while item 168 was built (2026-12-27). `jest-junit` leaves a test file that does not load out of its report. `shipcraft` judges a suite by its report, so the file does not exist for it: with a test file that requires a module that is not there, jest exits 1 and `shipcraft ci` ends `CI ok`, even when every test file of the suite is broken; `shipcraft red` says "the suite passed". pytest, vitest and gotestsum write such a file as a failing case. `jest-junit` does too when its option `reportTestSuiteErrors` is on, and an environment variable turns it on.

**A fix: 2.103.1.** `ci` approving a commit whose tests did not run breaks what `ci` promises, since jest's first command in 2.0.0: `red --fix --reported-at 2026-12-27T22:00-03:00 --fixes-release v2.0.0`.

**What jest writes** (measured 2026-12-28 with jest 29.7.0 and jest-junit 16.0.0, and jest 30 and jest-junit 17.0.0, the command `init` writes). For a file whose `require` fails, with a syntax error, that throws at its top level, with a failing top-level `expect`, or that holds no test:
- without the option: nothing, and exit 1;
- with `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true`: `<testsuite name="test/bad.test.js" errors="1" ...>` with two `<testcase classname="Test suite failed to run" name="test/bad.test.js" time="0">`, the first with an `<error>`, the second with a `<failure>`. `classname` is this fixed text whatever `JEST_JUNIT_CLASSNAME` says, when `jest-junit` runs once in the run.
- A failing `beforeAll` and a file of skipped tests are written the same with and without it.
- A config jest cannot use (a setup file that does not exist) writes no report: `no-report`, as today.
- `jest-junit` reads the option from the reporter's options, then `package.json`, then the environment; the last one wins. The variable exists since 12.0.0. `JEST_JUNIT_OUTPUT_FILE`, which `init`'s command needs, exists since 12.1.0, so every suite with that command that reports at all knows the option.

1. **A run of the whole suite asks for these files.** Two runs judge a whole suite: `ci`'s, and `red`'s full first run (every suite, with or without the checks before it: items 55 and 65 say when `red` runs it). In them, and only in them, each suite command starts with `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true` in its environment, whatever the command, language or runner, since a command such as `npm test` does not say it runs jest. It replaces an inherited value. A value the command itself sets wins, as in any shell. Every other command `shipcraft` runs sees what the caller's environment holds: the runs that look only at some files (the hook's, `red`'s narrowed first run, `red`'s second run), checks, `[build]`, `init`'s own runs, the reviewer, git and `gh`.

   Why not in the narrowed runs: there jest can be handed files its own config leaves out, and an old broken file the change did not touch, so a RED that is right would be refused.
2. **What follows, with today's rules.** The file is a case that did not pass, `Test suite failed to run::<path>` (with the suite's prefix, as any case). Outcomes are read as today: `<error>` is an error, and the worst of a repeated id counts.
   - `ci` with no open cycle refuses `suite-red`, and the row's `failed` holds the id once.
   - `red`, in its full run, refuses `error-before-assertions`, with the stub hint, as for a pytest module that does not import. It locks nothing, so no lock holds a case that disappears when the file loads. A RED whose only new test file does not load holds no case in the narrowed run, so today's fallback already takes it to the full run.
3. **What `ci` prints.**
   - Item 168 gains a fourth shape of load failure: a `<testcase>` whose `classname` is exactly `Test suite failed to run`, whose `name` is not empty, and that has an `<error>` or a `<failure>`. So when every case a jest suite reported is like this, `ci` prints item 168's three lines for that suite. The other three shapes, and everything else in item 168, do not change.
   - When `ci` prints today's ordinary `suite-red` text (no suite ran no test) and at least one failing id has a `<testcase>` of this fourth shape, the first two lines stay and `Next` is, in one line:

     ```
     Next: fix the code, or open the new test cycle with `shipcraft red`; jest could not run <n> file(s) ("Test suite failed to run"): fix each, or leave it out in jest's own config (testPathIgnorePatterns)<copy>
     ```

     `<n>` is how many such ids there are, in all suites, each once. `<copy>` is item 168's: empty, or `; CI judged a copy of HEAD, without your uncommitted files` when the suites ran on a copy. Jest's own config is read at HEAD, so that way out works in the same PR, while a change to `.shipcraft.toml` counts only once it is on the base.
   - In every other case `suite-red` is today's text, byte for byte. `error-before-assertions` keeps its text.

**Measure and revert.**
- **Metric:** over the next 5 `suite-red` rows with a `Test suite failed to run::` id, 0 name a file that jest itself counts as passed or that the project's own test command leaves out.
- **Revert:** a release stops setting the variable. A project can opt out by writing `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=false` in its suite's command; `ci` reads the command from the base, so it counts once it is there.

**Known limits.**
- A project whose base already holds a jest file that does not load is refused by `ci` from this version until the file is fixed, removed, or left out in jest's config. Often it is a file jest should not run (a Playwright spec that `npm test` leaves out by a flag `init`'s command does not have).
- `red`'s full run refuses for such a file even when the change did not touch it. A narrowed run does not see it: keep.
- A RED with two new test files, one that fails by assertion and one that does not load: the narrowed run stands and locks the first, as today; the second is reported as a support file (item 65), and `ci` refuses it once the cycle closes.
- With an open cycle, `ci` does not judge the rest of the suite (item 168).
- `ci` on a dirty tree runs a copy, where a folder git ignores is a link: a transform that depends on the file's place (`.babelrc` for generated code) can fail there and not on a clean tree. Before, that file was silently not run; now it is refused, and `<copy>` says a copy was judged.
- `jest-junit` before 12 (with a command of the project's own) does not know the option: as today. So does another reporter that leaves the file out.
- `jest-junit` twice in one run (`testResultsProcessor` and `--reporters`): the second pass writes the file as `<path>:: undefined` and a hook failure. `ci` refuses with today's text.
- A custom jest runner that reports a skipped file with no tests in it: `jest-junit` writes it as a failure.
- A failed top-level `expect` is written like a file that does not load, so it gets the same texts. No test of that file ran.

**Current behavior** on the paths this item touches, each marked keep or change:
- The environment of a suite command: the caller's, without `SHIPCRAFT_CASES`, `SHIPCRAFT_FILES` and `SHIPCRAFT_STEP` (then set as items 22 and 165 say), in the hook or on a copy without `GIT_DIR`, `GIT_INDEX_FILE` and `GIT_WORK_TREE` (item 57), with the caller's `TMPDIR`: keep. Change: the one variable, in the two runs of point 1. Nothing removes it at start, so a `shipcraft` run inside a suite command inherits it.
- The verdict comes from the report, not from the runner's exit status, and a report with no case passes: keep.
- `ci`'s order, its other refusals, its row's fields and its exit codes: keep. Change: the verdict where a jest file did not load, and the texts of point 3.
- `pr` with `ci = "local"` takes the child's verdict: it has pushed the branch and created or updated the PR; it frees its CI slot, publishes `shipcraft/ci` as failure, skips the review, posts the summary, ends with `PR #<n> is not ready: CI refused: <reason>`, records `ci-refused` and undoes nothing: keep.
- `red`: its build, checks, narrowed first run, when it falls back to the full run (items 55 and 65), second run, lock, and the order of its refusals: keep. Change: in the full run, a jest file that does not load refuses `error-before-assertions`. Before, `red` said the suite passed, locked the other cases, or, in `red --redo`, refused `redo-drops-case`.
- The hook, whole: its environment, suites, jest exclusions, refusals (a RED's own file that stops loading refuses `control-failed` when the lock has a control in it, item 98, else `case-missing`), its close mark and the lock it closes and stages: keep.
- Temporary files: JUnit files in the caller's temporary folder and list files are removed after use; what a runner writes in the tree stays; output logs, their cut and their full mode (items 139, 149): keep.
- `init` and the command it writes for jest, its `.shipcraft.toml`, and what it tries: keep. No config changes.
- Standing effects a case may meet: a row in `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes; the lock `red` writes and `init`'s `.gitkeep`; the post-commit hook's own `chore(shipcraft): close lock <id>` commit; `red.log`, `hook.log` and `ci.log` under `shipcraft/output`; suites run in the tree when it is clean, on a copy (removed after) when it is dirty and there is no `[build]`; `[build]`'s output left in the tree: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **The version:** 2.103.1 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- **Must keep passing unchanged:** item 165 (`v1-165.*`, the step in each environment; `docs` reads its paragraph whole), item 22's environment cases (`v1-22.ambiente-red`, `ambiente-ci`, `ambiente-verifica`, `ambiente-build`), item 57 (the hook's git variables), item 53 (`v1-53.environment`), item 45 (`v1-45.red-order`, `ci-order`, `red-shell-status`, `ci-shell-status`), item 131 (`v1-131.probe-*`), item 168 (`v1-168.*`: the other shapes; `control-mixed`, a vitest load failure beside a passing case keeps today's `Next`; `mixed`; `docs`, whose link stays right after item 97's), item 97 (the row), items 140 and 155 (real jest: `v1-140.repro-*`), items 13, 22, 55, 65 and 66 (jest's exclusions, the map of cases to files, support files, `error-before-assertions`), item 46 (`red --redo`), item 81, item 52, item 98 (controls), `v1-3.2-ci-local-publica-status`, `v1-3.2-ci-falha-sem-revisao`, `v1-38.pr-publication-refused` (`pr` after a failed CI), items 116 to 119 (every file they cap stays at most 600 lines).
- `docs/spec.md`: the paragraph on `SHIPCRAFT_STEP` in section 6 is followed by a paragraph on point 1 and a link to this item; section 2's sentence on `ci` and the `suite-red` row of the codes table do not change; section 11's version. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item169.sh`, ids `v1-169.<name>`. Real jest comes from the packages and cache item 140's cases use; the rest is a case-owned command that writes canned JUnit. No commit skips or disables a hook, in fixtures too. The battery itself may run inside a suite command, so no case reads its own environment: each removes `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS` from it, or sets the value it needs, before it runs `shipcraft`. About 16:
- **reproduction first**, `real-ci-one`: top-level keys with `init`'s jest command, already on the base, a clean tree; the branch adds, beside a healthy test file, `test/bad.test.js`, which requires a module that does not exist: on main `ci` ends `CI ok`, exit 0; after, exit 1, `shipcraft refused: the suite fails at HEAD and there is no open cycle`, today's `Why`, point 3's `Next` with 1 file and no `<copy>`, code `suite-red`, `failed` `["Test suite failed to run::test/bad.test.js"]`, `failed_count` 1 (1);
- `real-ci-all`: the same with every file so: `shipcraft refused: there is no open cycle, and 1 suite(s) ran no test at HEAD: . (root .)`, item 168's `Why` and its `Next` with `test_command` and `<base>` (1);
- `real-red`: a new test file whose module does not exist, no other change: `error-before-assertions`, exit 1, the id in its first line, no lock written (1); `real-red-stub` (control): with the stub, `red` locks the file's one failing case, and the implementation closes it (1);
- `real-red-old` (control): the base holds an old jest file that does not load and the change adds a file that fails by assertion: `red` locks that case, narrowed, no fallback (1);
- `real-hook-fail` (control): `ci` with no open cycle on a file whose `beforeAll` fails: `suite-red`, today's three lines, `failed` the block's tests (1);
- the variable, from a command that records it: `true` in `ci` on a clean tree and on a copy, and in `red`'s full run, with an inherited `false` and with nothing inherited (2); the inherited `false`, or nothing, in the hook, `red`'s narrowed and second runs, a check and `[build]` (2, controls); `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=false` written in the command wins in `ci` (control) (1);
- canned, two `[[suite]]` tables `web` and `api` on the base: `web` holds only fourth-shape cases (an `<error>` and a `<failure>` of one file, an `<error>` alone) and `api` passes: item 168's text naming `web (root <root>)` alone, `failed` with the `web:` prefix (1); both suites mixed, with a passing case each, one of them with two such files: point 3's `Next` with 3 files (1); the same on a dirty tree: `<copy>` (1);
- canned, not the shape, today's text byte for byte: `classname` with a trailing space; an empty `name`; that `classname` on a passing and on a skipped case, beside a real failure (control) (1);
- docs: the link, the paragraph, the version against the binary (static) (1).
