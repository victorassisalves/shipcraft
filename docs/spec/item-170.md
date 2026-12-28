# `red` refuses a vitest file that fails outside its tests (item 170)

Found while item 168 was built (2026-12-27). When a vitest test file fails outside any test, vitest reports the file itself as a failing case, `test/neu.test.js::test/neu.test.js`. A run where the file loads never reports that case, only its tests. `shipcraft red` locks it. The usual way there is a RED that imports a module that does not exist yet, with no stub: `red` says `RED locked`, the RED commit passes, and the commit that creates the module is refused `case-missing`, whose `Next` talks about filters. `red --redo` refuses `redo-drops-case`. Only `red --replace` (item 159) gets out, and nothing says so.

**A fix, but not a patch: 2.104.0.** It adds a refusal code (`file-failed`), and `red` refuses a RED it used to lock. Nothing breaks a config, a lock or a command. Since vitest's first lock in 2.0.0: `red --fix --reported-at 2026-12-27T22:11-03:00 --fixes-release v2.0.0`.

**What vitest writes** (measured 2026-12-28 on 1.6.1, 2.1.9, 3.2.7, 4.1.12 and 5.1.2, the same in all): `<testsuite name="test/neu.test.js" ...><testcase classname="test/neu.test.js" name="test/neu.test.js" ...><failure message="..." type="...">`, when
- an import does not resolve, the file has a syntax error, or it holds no test (`type="Error"` or similar): the only case of the file;
- an `expect` at the top level fails (`type="AssertionError"`): the only case of the file;
- a `beforeAll` at the top level throws: beside the file's tests, each skipped;
- an `afterAll` at the top level throws: beside the file's tests, with their own outcomes.

With `test.projects` run from the root, the suite's name and `classname` are `packages/a/test/neu.test.js`; `name` is that path on 1 and 2, and `test/neu.test.js` on 4 and 5. A dynamic `import()` inside a test fails that test, under its own name: a RED that locks as today.

1. **A file case.** Read on each JUnit document by itself, by the report reader and the decoding of today (item 168): a `<testcase>` that has a `<failure>` child and no `<error>` child; whose `classname` is not empty and is the `name` of its parent `<testsuite>`; and whose `name` is not empty and is that text, or its end after a `/`. This is item 168's first shape without its last condition: the failure's `type` and text do not count, whatever the suite's command, language or runner. An id is a file case when at least one `<testcase>` with that id is one and the id's outcome (its worst, as today) is failed. In a config with suites, the id has its suite's prefix, as any case.
2. **`red` refuses it.** When a file case is among the cases `red` would lock as failing, it refuses `file-failed`, exit 1, on stderr, and writes no lock:

   ```
   shipcraft refused: the suite failed outside any test in: <list>
   Why: vitest reports a test file as a case only while the file fails outside its tests (an import, a syntax error, no test, a hook or an assertion at its top level), so a lock on it could never close
   Next: <stub>, or move what fails at the file's top level into a test; then run `shipcraft red` again
   ```

   - `<list>` is every file case among them, in byte order, as other refusals cut lists (`a, b, c and 2 more`), each on one line as in item 52. `<stub>` is the sentence `error-before-assertions` starts its `Next` with, by the config's `lang`.
   - One file case is enough: a RED with a good failing test and a file that did not load is refused whole, as item 52 does with a group.
   - **When.** After the cases item 81 leaves out and after `suite-without-tests`, right before item 53's second run. So an old broken file the RED did not touch, which item 81 leaves out today, does not refuse a good RED: that RED locks as today, with item 81's line. Where item 81 leaves nothing out (`--all`, a merge base that cannot be read, a suite whose cases cannot be mapped, or every failing case outside the RED), `red` would have locked the old file's case, so it refuses.
   - `red --replace` refuses the same way (its last words are today's for its other refusals, `run \`shipcraft red\` again`), and leaves the old lock as it was.
   - `red --redo` refuses the same way, the lock file untouched, with `run \`shipcraft red --redo\` again`. When a file case it names is a case of HEAD's open lock (a lock written before this version), its `Next` ends instead with `then run \`shipcraft red --replace --reason "<why>"\``, the literal text `<why>`, since a redo cannot drop that case.
   - The row is a refusal's as today, with `code` `file-failed` and `reason` the first line without `shipcraft refused: `. `shipcraft red` in `Next` is routed as in every refusal (item 146).

**Measure and revert.**
- **Metric:** over the next 5 `red` rows with `file-failed`, 0 name a real test. And 0 new `case-missing` rows whose `reason` names a vitest file case.
- **Revert:** a release drops the check.

**Known limits.**
- A lock already written with such a case stays: the hook still says `case-missing` with today's text. The way out is `red --replace --reason "<why>"` with the module (or a stub) in the tree.
- A test at the top level whose name is its file's path, or the end of it after a `/` (`test("neu.test.js", ...)`), reads as a file case when it fails. Rename it.
- Go: `gotestsum` reports a package that does not build, or that ends before its tests, as `TestMain`, and `red` locks that too when the suite has no `check`. The command `init` writes has `go vet`, which refuses first. Left for its own item.
- A failed `afterAll` of a `describe` block is still locked under the block's name (item 52's known limit).
- A junit reporter told to write another `classname` or suite name (`classnameTemplate`, `suiteName`): as today.

**Current behavior** on the paths this item touches, each marked keep or change:
- `red`'s order: config, `lock-open`, `install-not-committed`, item 59's warning, `[build]`, `check`, the first run and its notices on stdout, `no-report`, `error-before-assertions`, `group-failed` (also when another file has a file case: `v1-52.precedence`), for `--redo` `redo-drops-case`, `red-already-passes`, item 81's leaving out, controls, `suite-without-tests`, the second run and `red-not-reproduced`, the lock: keep. Change: `file-failed` between `suite-without-tests` and the second run, so that run does not happen then.
- What a refusal at that point leaves: no lock and no lock folder made by it, one `red` row, `red.log` (items 139 and 149), what the build, check and suite wrote, no item 53, 81 or 98 line on stdout: keep.
- The hook, `ci`, `status`, `report`, `close`, `init` and the review: how they judge a file case, their texts and their rows: keep. `ci` with no open cycle refuses a file that does not load as items 168 and 169 say.
- The lock's format, its fields and what an accepted RED writes: keep.
- pytest and jest: a module that does not import is `error-before-assertions`: keep.
- Standing effects a case may meet: a row, best effort, in the common `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes; the lock `red` writes and `init`'s `.gitkeep`; the post-commit hook's own `chore(shipcraft): close lock <id>` commit; `red.log`, `hook.log` and `ci.log` under `shipcraft/output`: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **Must keep passing unchanged:** item 52 (`v1-52.*`; `precedence` puts a file case beside a group and expects `group-failed`), item 81 (`v1-81.*`), item 53 (`v1-53.*`), item 98 (controls), item 46 (`red --redo`), item 159 (`red --replace`), item 55, 60, 65 and 66 (the narrowed run), item 30 (`suite-without-tests`), item 168 (`v1-168.*`, item 168's shape keeps its last condition in `ci`), item 169 (`v1-169.*`), items 51, 71, 132, 154 and 167 (real or canned vitest), item 146 (`v1-146.red-stub`: how `Next` is routed), items 139 and 149, items 116 to 119 (every file they cap stays at most 600 lines).
- **The version:** 2.104.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- `docs/spec.md`: a link to this item right after item 52's; `file-failed` in `red`'s row of the commands table, after `group-failed`, and in the codes table. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item170.sh`, ids `v1-170.<name>`. Real vitest comes from the packages and cache item 168's cases use, in plain JavaScript with no `check`; the rest is a case-owned command that writes canned JUnit. No commit skips or disables a hook, in fixtures too. About 16:
- **reproduction first**, `real-missing`: `init`'s vitest command, a new test file that imports a module that does not exist. On main `red` locks the file's own id. After: exit 1, the three lines of point 2 with the Node stub sentence and the one id, code `file-failed`, no lock; then, with a stub in the tree, `red` locks `test/neu.test.js::neu`, and the RED commit and the GREEN commit pass and the lock closes (1);
- `real-top`: four files, a failed top-level `expect`, a throwing top-level `beforeAll`, a throwing top-level `afterAll` beside a failing test, and a file with no test: one refusal, the list cut after three (1);
- `real-old` (control): the base holds a broken file the RED does not touch, and the RED changes a test file and `.shipcraft.toml`, so every suite runs: it locks its own test, and item 81's line names the old file (1);
- `mixed`: a good failing test beside a file case: refused, only the file case is named, no second run (the command counts its runs), no lock (1);
- `all`: `real-old`'s layout, canned, with `--all`: refused, naming the old file (1);
- `project-name`: `name` is the end of `classname` after a `/` (1); `prefix`: two suites, the ids with their prefix, byte order (1); `repeated`: the same id also passes once (1);
- controls, each locks as today: `real-dynamic` (a dynamic `import()` inside a test), `other-suite` (`classname` is not the parent suite's name), `not-a-tail` (`name` ends the path but not after a `/`) (3);
- `redo`: a committed good RED whose file then stops loading, its old case still reported by a second file so that `redo-drops-case` does not come first: `file-failed`, the lock's bytes unchanged, `--redo` in `Next` (1); `redo-held`: a sealed lock that holds the file case, the file still broken: `Next` ends with `--replace` (1); `replace`: that same lock, `red --replace` with the file broken is refused with the old lock unchanged, and with the module in the tree it locks the test (1);
- `order`: `suite-without-tests` comes first when the suite's globs match no file (1);
- `docs`: the version, the link, the commands row and the codes row (1).
