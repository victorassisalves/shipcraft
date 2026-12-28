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

1. **A suite that reported no test, though it has test files.** Both must hold:
   - the suite's own report, read as today, holds no `<testcase>` at any depth. A skipped case is a case. It is judged per suite, by its place in the config, before reports are merged;
   - HEAD's tree holds at least one test file of the suite: a regular file (mode `100644` or `100755`; not a link or a submodule) that
     - the suite's globs match, as they match today;
     - has a test's name by item 59's rule (`test_*.py`, `*_test.py`, `*_test.go`, `*.test.<ext>` or `*.spec.<ext>` with item 59's JS and TS extensions);
     - is in no folder, at any depth of its path from the repository's root, named exactly `testdata`, `fixtures` or `helpers` (the support folders of `init`'s globs; Go ignores the first);
     - and is not also matched by the globs of another suite of the config whose report holds a case: that suite answers for it.

   The tree is HEAD's as git lists it (`git ls-tree -r -z`), also when the suites ran on a copy, with paths decoded as `shipcraft` decodes git's paths today; a path that is not UTF-8 is not a test file. It is read only when some suite's report is empty and nothing refused before. When git cannot list it, or read a config of point 3, `ci` fails as other failed git reads do, exit 2.
2. **`ci` refuses.** Where `ci` would end `CI ok` after running the suites, no cycle is open at HEAD, and at least one suite is like point 1 and not let through by point 3, it refuses `suite-empty`, exit 1, on stderr:

   ```
   shipcraft refused: <n> suite(s) have test files and reported no test at HEAD: <list>
   Why: the runner found, selected or built none of those files, or a later run in the same command overwrote the report, so nothing shows they were tested
   Next: run the suite's command in its root and see why it reports no test: the runner's own config (vitest's include, pytest's testpaths, python_files or markers, Go's build tags), or <keys> in .shipcraft.toml; if CI should not run those files, narrow <globs> to the files this suite runs<base><copy>
   ```

   - `<list>` is each such suite as `<name> (root <root>, <file>)`, in the config's order, cut after three as other refusals cut lists. `<name>` and `<root>` are shown as in item 168's list; `<file>` is the first of the suite's test files (point 1) in byte order, its path from the repository's root, escaped the same way.
   - `<keys>` is item 168's: `` `root` or `command` `` with `[[suite]]` tables, `` `test_command` `` with top-level keys. `<globs>` is `` its `globs` `` and `` `test_globs` ``.
   - `<base>` is empty, or, when the base's config judges the range, `; a change to this suite in .shipcraft.toml can go in this range`. `<copy>` is item 168's.
   - `Next` names no `shipcraft` command, so nothing is routed (item 146). The row's `code` is `suite-empty`, its `reason` the first line without `shipcraft refused: `, with no `failed` or `failed_count`. `report` counts it as it counts any refusal that is not `suite-red` (items 109 and 123).
   - A report that is not green refuses `suite-red` first, with today's texts, also when another suite is empty.
3. **A range that changes the suite itself is let through.** `ci` judges by the base's `.shipcraft.toml`, so a wrong `root` or `command` there would also refuse the change that fixes it. When the base's config judges the range, a suite like point 1 is let through when both hold:
   - HEAD's config has no suite with the same name, root, command and globs (the values of the committed file as `ci` reads a config today, validated and with paths and globs normalized as item 30 says, globs in order; the top-level form is a suite without a name), or HEAD has no `.shipcraft.toml`;
   - the config at the merge base of the base and HEAD has that same suite, so it is this range that changed it, and not the base that moved. With no merge base, no `.shipcraft.toml` there, or one that `ci` would refuse as invalid, the suite is not let through; only a failed git read is exit 2 (point 1). An invalid config at HEAD or at the base is refused before the suites run, as today; the working tree's file is never read.

   A change elsewhere in the file, a comment or another suite, lets nothing through. When every suite like point 1 is let through, `ci` passes as today, and prints on stdout, before any merge warning and `shipcraft: CI ok.`:

   ```
   shipcraft: warning: <n> suite(s) have test files and reported no test at HEAD: <list>; not refused, since this range changes or removes them in .shipcraft.toml, which CI judges by the base's
   ```

   When some are not, the refusal lists those alone, and there is no warning.

**Measure and revert.**
- **Metric:** over the next 5 `ci` rows with `suite-empty`, each is a suite whose tests should have run, or whose globs match files it does not run.
- **Revert:** a release drops the check.

**Known limits.**
- A project whose base already has such a suite is refused by `ci` from this version. The ways out are the runner's config, or the suite's `root`, `command` or globs in the same PR (point 3).
- A suite whose only test files are meant not to run in CI (Go files behind an `integration` tag, Playwright `*.spec.ts` files vitest leaves out, a Go file with benchmarks alone) is refused, also right after `init` said `ready`, since `init` writes a suite for any package whose files match its globs. The way out is narrower globs, which go in the same PR; an empty list is one. The locks no longer protect the files left out. A config must keep one suite: with no command, `ci` refuses `no-report`, as today.
- A command that picks tests by change (`vitest --changed`, `pytest --testmon`, a monorepo tool's "affected") and picks none is refused. `ci` runs the whole suite: such a command can tell `ci` apart by `SHIPCRAFT_STEP` (item 165).
- Several runs in one command that write the same `{junit}`: only the last report counts, as today; when it is empty the suite is refused.
- A tracked file left out by a sparse checkout still counts.
- Test files the build generates and git does not track do not count: a suite with only those passes when empty, as today.
- Test files with other names (Rust's `tests/*.rs`, `__tests__/x.js`, Django's `tests.py`, `--lang other`): an empty report passes, as today.
- Some tests ran and others were left out: not seen.
- With an open cycle at HEAD the rest of the suite is not judged (item 168). The hook and `red` do not change: on an empty report `red` refuses `red-already-passes` with `the suite passed (0 case(s))`.
- `suite_checks` and a docs-only PR run no suite, so nothing is judged (items 40 and 62).

**Current behavior** on the paths this item touches, each marked keep or change:
- `ci`'s order: configs, the first-install line, the range's commits, `suite_checks`, docs only, `build-dirty-tree`, the copy, `[build]`, the suites, `no-report`, the locks at HEAD (`case-missing`, `case-skipped`, `lock-not-closed` and the rest), `suite-red`, the merge warnings on the default branch, `CI ok`, item 44's line on who publishes: keep. Change: `suite-empty` between `suite-red` and the merge warnings; point 3's warning in the same place.
- The verdict comes from the report, not from the runner's exit status; a report with no case passes when the suite has no test file: keep.
- `pr` with `ci = "local"` takes the child's verdict: it has pushed the branch and created or updated the PR; it frees its CI slot, publishes `shipcraft/ci` as failure, skips the review, posts the summary, ends with `PR #<n> is not ready: CI refused: <reason>`, records `ci-refused` and undoes nothing: keep.
- `init`, `red` and the lock it writes, the hook, `close` and its closing commit `chore(shipcraft): close lock <id>`, `status`, `merge`: keep.
- Temporary files, the copy and its removal, `ci.log` and its cut and full modes (item 149), exit codes: keep.
- Standing effects a case may meet: a row, best effort, in the common `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes, none when it closes nothing, `pr`; suites, checks and the build run with the caller's `TMPDIR`; what the build and the runner write in the tree stays; `init`'s `.gitkeep`; `ci.log` under `shipcraft/output`; suites run in the tree when it is clean, on a copy when it is dirty and there is no `[build]`: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **Must keep passing unchanged:** item 168 (`v1-168.*`; `control-empty` has no file with a test's name, so it still passes), item 169 (`v1-169.*`), item 128 (`v1-128.ci-first`, `ci-pr`, `ci-suite-fails`), item 59 (its names and its warning), items 40 and 62, item 44, item 97 (the row), items 109 and 123, item 146, item 149, items 57 and 16a (the copy, the build), item 5 (merge warnings), item 164, item 167 (`init`'s tries), item 38 (`v1-38.pr-publication-refused`, `ci-config-locks`, `ci-config-locks-many`), item 45 (`v1-45.ci-order`, `ci-shell-status`), item 22 (`v1-22.ambiente-ci`), item 170 (`v1-170.docs`), item 30 (`v1-30.1-ponto`, `barra`, `ambos`, `dupla`, `glob-ponto`), item 31 (`v1-31.1-ci-toml-invalido`, `ci-suite-sem-comando`, `ci-head-valido-arvore-invalida`, `ci-apaga-config`), `v1-3.2-ci-local-publica-status`, `v1-3.2-ci-falha-sem-revisao`, `v1-128.ci-deletes`, items 116 to 119 (every file they cap stays at most 600 lines).
- **The version:** 2.105.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- `docs/spec.md`: section 2's sentence on what `ci` refuses, a link to this item right after item 168's (whose place after item 97's is pinned), and `suite-empty` in the codes table. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item171.sh`, ids `v1-171.<name>`. Real runners come from the packages and caches earlier items use, with no `check` but where said; the rest is a case-owned command that writes canned JUnit. No commit skips or disables a hook, in fixtures too. About 25:
- **reproduction first**, `real-pytest`: top-level keys, on the base a failing `tests/test_a.py` and a `pytest.ini` whose `testpaths` is a folder without tests; the branch changes another file: on main `CI ok`, exit 0; after, exit 1, the three lines with `. (root ., tests/test_a.py)`, `test_command`, `test_globs` and `<base>`, code `suite-empty`, no `failed`; then `pytest.ini` fixed on the branch gives `suite-red` (1);
- `real-vitest` (`include` elsewhere) and `real-go` (a build tag, runner exit 0) (2);
- `real-init-node`, `real-init-python`, `real-init-go` (controls): a committed project with its manifest and one source file (Go: a package `go vet` accepts) and no test, real `init`, its output committed, another commit, `ci --base HEAD~1`: `CI ok`, then item 44's line (3). These keep the `check` `init` writes;
- `suites`: four empty suites and a healthy one with its own files: the config's order, cut after three (1); `first-file`: the first in byte order; an earlier `conftest.py`, runner config, link, untracked file and `testdata/x_test.go` are not it (1);
- `overlap` (control): a root suite with no test of its own and a nested suite that ran, the same `**` globs: `CI ok` (1); `overlap-both`: the same with both reports empty: both listed (1);
- `skipped` (control): one skipped case passes (1); `names` (control): only `conftest.py`, a runner config, `testdata/a_test.go`, `tests/fixtures/test_x.py` and `tests/a.rs` match the globs: passes (1); `red-first`: one suite red, one empty: `suite-red` (1); `open` (control): a cycle whose locked case still fails at HEAD, beside an empty suite: passes (1);
- `config-change`: the base's suite has a wrong command and the branch fixes it: point 3's warning, then `CI ok` and item 44's line, exit 0, a passed row; then, with that on the base, a next commit is `CI ok` with no warning (1); `config-globs`: the only suite's test file is not for CI, the branch narrows `test_globs`: the same two steps (1); `config-removed`: the branch deletes `.shipcraft.toml`: warning and `CI ok` (1);
- `config-comment`: the branch only adds a comment, in a second range changes another suite, and in a third only respells the suite's `root` and globs (`./`, a doubled or trailing `/`): refused each time (1); `config-uncommitted`: the fix to the suite is only in the working tree: refused, with `<copy>` (1); `config-stale`: main changes the suite after the branch left and the branch does not: refused (1);
- `first-install`: the base has no config, HEAD's suite is empty: item 128's line on stdout, then the refusal with no `<base>` (1);
- `dirty`: a dirty tree whose only test file is untracked passes; with a tracked one too, refused, that file named and `<copy>` (1); `pr`: `pr` with `ci = "local"` ends `PR #<n> is not ready: CI refused: <reason>`, `shipcraft/ci` as failure, no review, a `pr` row `ci-refused` (1); `docs`: the version, the link, section 2 and the codes row (1).
