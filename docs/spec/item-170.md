# `red` refuses a vitest file that fails outside its tests (item 170)

Found while item 168 was built (2026-12-27). When a vitest test file fails outside any test, vitest reports the file itself as a failing case, `test/neu.test.js::test/neu.test.js`. A run where the file loads never reports that case, only its tests. `shipcraft red` locks it. The usual way there is a RED that imports a module that does not exist yet, with no stub: `red` says `RED locked`, the RED commit passes, and the commit that creates the module is refused `case-missing`, whose `Next` talks about filters. `red --redo` refuses `redo-drops-case`. Only `red --replace` (item 159) gets out, and nothing says so.

**A fix, but not a patch: 2.104.0.** It adds a refusal code (`file-failed`), and `red` refuses a RED it used to lock. Nothing breaks a config, a lock or a command. Since vitest's first lock in 2.0.0: `red --fix --reported-at 2026-12-27T22:11-03:00 --fixes-release v2.0.0`.

**What vitest writes** (measured 2026-12-28 on 1.6.1, 2.1.9, 3.2.7, 4.1.12 and 5.1.2, the same in all): `<testsuite name="test/neu.test.js" ...><testcase classname="test/neu.test.js" name="test/neu.test.js" ...><failure message="..." type="...">`, when
- an import does not resolve, the file has a syntax error, or it holds no test (`type="Error"` or similar): the only case of the file;
- an `expect` at the top level fails (`type="AssertionError"`): the only case of the file;
- a `beforeAll` at the top level throws: beside the file's tests, each skipped;
- an `afterAll` at the top level throws: beside the file's tests, with their own outcomes.

With projects run from the root (a `vitest.workspace` file on 1 and 2, `test.projects` from 3 on), the suite's name and `classname` are `packages/a/test/neu.test.js` and `name` is `test/neu.test.js`, on all five. A dynamic `import()` inside a test fails that test, under its own name: a RED that locks as today.

1. **A file case.** Read on each JUnit document by itself, by the report reader and the decoding of today (item 168): a `<testcase>` that
   - has a `<failure>` child and no `<error>` child;
   - has a `classname` that is not empty and is the `name` of its direct parent `<testsuite>`;
   - has a `name` that is not empty and is that text, or its end after a `/`; and
   - whose `classname` names a test file: it is one of the paths `red` is about to write in the lock's `files` (already read and hashed at that point, so nothing new is read), or the end of such a path after a `/`, byte for byte.

   The first three are item 168's first shape without its last condition: the failure's `type` and text do not count. The fourth keeps out reports whose classes are not files: cargo-nextest's crate `adder` with a root test `adder`, or jest-junit and vitest 5 told to write describe titles (`describe("add")` with `test("add")`). The rule holds whatever the suite's command, language or runner. An id is a file case when at least one `<testcase>` with that id is one and the id's outcome (its worst, as today) is failed; an id that is also an error is `error-before-assertions`, as today. In a config with suites, the id has its suite's prefix, as any case.
2. **`red` refuses it.** When a file case is among the cases `red` would lock as failing, it refuses `file-failed`, exit 1, on stderr, and writes no lock:

   ```
   shipcraft refused: the suite failed outside any test in: <list>
   Why: vitest reports a test file as a case only while the file fails outside its tests (an import, a syntax error, no test, a hook or an assertion at its top level), so a lock on it could never close
   Next: read the file's error in the suite's output and fix its cause: for a missing module, <stub>; move an assertion or a hook at the file's top level into a test; rename a test that has its file's path as its name; then run `shipcraft red` again<all>
   ```

   - `<list>` is every file case among them, in byte order, as other refusals cut lists (`a, b, c and 2 more`), each on one line as in item 52. `<stub>` is the sentence `error-before-assertions` starts its `Next` with, by the config's `lang`. `<all>` is empty, and always so when `Next` is a held lock's below, or, when `--all` was given, `; without --all, red leaves out the files this RED did not change`.
   - One file case is enough: a RED with a good failing test and a file that did not load is refused whole, as item 52 does with a group.
   - **When.** After the cases item 81 leaves out, after `setup-unreadable` (items 132 and 140) and after `suite-without-tests`, right before item 53's second run. So an old broken file the RED did not touch, which item 81 leaves out today, does not refuse a good RED: that RED locks as today, with item 81's line. Where item 81 leaves nothing out (`--all`, a merge base that cannot be read, a suite whose cases cannot be mapped, or every failing case outside the RED), `red` would have locked the old file's case, so it refuses.
   - `red --replace` refuses the same way, and leaves the old lock as it was. Its `Next` says `then run \`shipcraft red --replace --reason "<why>"\` again`, with the literal text `<why>`: plain `red` would refuse `lock-open`. Its other refusals keep their texts.
   - `red --redo` refuses the same way, the lock file untouched, with `run \`shipcraft red --redo\` again`. When any of the file cases, printed or cut from the list, is a case of HEAD's open lock (a lock written before this version), a redo cannot drop it, so in place of `then run ... again` it says `then run \`shipcraft red --replace --reason "<why>"\`, or, if a commit after the RED changed more than Markdown, open the new RED on a new branch from the base` (item 159's rule).
   - The row is a refusal's as today, with `code` `file-failed` and `reason` the first line without `shipcraft refused: `. `shipcraft red` in `Next` is routed as in every refusal (item 146).

**Measure and revert.**
- **Metric:** over the next 5 `red` rows with `file-failed`, 0 name a real test. And over the next 20 locks written by 2.104.0 or later, 0 hold a vitest file case.
- **Revert:** a release drops the check.

**Known limits.**
- A lock already written with such a case stays: the hook still says `case-missing` with today's text. The way out is `red --replace --reason "<why>"` with the module (or a stub) in the tree, while no commit after the RED changed more than Markdown and the lock is format 5 or later (item 159); otherwise a new RED on a new branch from the base.
- A test at the top level whose name is its file's path, or the end of it after a `/` (`test("neu.test.js", ...)`, or a `test.each` over the test files that reaches its own), is written exactly like a file case, so a good RED is refused; `Next` says to rename the test. An open lock that holds such a test can no longer be redone while it fails; `red --replace` after the rename is its way out.
- Go: `gotestsum` reports a package that does not build, or that ends before its tests, as `TestMain`, and `red` locks that too when the suite has no `check`. The command `init` writes has `go vet`, which refuses first. Left for its own item.
- A failed `afterAll` of a `describe` block is still locked under the block's name (item 52's known limit).
- A test file no suite's globs match (item 59 warns about it) that does not load, beside others that match: its case is locked as today.
- A describe title that is the end of a locked path after a `/`, with a reporter that writes titles as classes, reads as a file case when its test has that name too.
- A junit reporter told to write another `classname` or suite name (vitest 5's `classnameTemplate` and `suiteNameTemplate`): a file that does not load is locked as today.

**Current behavior** on the paths this item touches, each marked keep or change:
- `red`'s order: config, `lock-open`, `install-not-committed`, item 59's warning, `[build]`, `check`, the first run and its notices on stdout, `no-report`, `error-before-assertions`, `group-failed` (also when another file has a file case: `v1-52.precedence`), for `--redo` `redo-drops-case`, `red-already-passes`, item 81's leaving out, controls, the files to lock (`setup-unreadable`, items 132 and 140; a file that cannot be read, exit 2), `suite-without-tests`, the second run and `red-not-reproduced`, the lock: keep. Change: `file-failed` between `suite-without-tests` and the second run, so that run does not happen then.
- What a refusal at that point leaves: no lock and no lock folder made by it, one `red` row, `red.log` (items 139 and 149), what the build, check and suite wrote, no item 53, 81 or 98 line on stdout: keep.
- The hook, `ci`, `status`, `report`, `close`, `init` and the review: how they judge a file case, their texts and their rows: keep. `ci` with no open cycle refuses a file that does not load as items 168 and 169 say.
- The lock's format, its fields and what an accepted RED writes: keep.
- Temporary files: the JUnit file in the caller's temporary folder and the lists under git's `shipcraft/tmp` are removed after use, and `red` removes that folder when it created it: keep. `red` runs in the working tree; `ci` in it when it is clean, else on a copy (items 57 and 168): keep.
- pytest and jest: a module that does not import is `error-before-assertions`: keep.
- Standing effects a case may meet: a row, best effort, in the common `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci`, one per lock `close` closes, none when it closes nothing; the lock `red` writes and `init`'s `.gitkeep`; the post-commit hook's own `chore(shipcraft): close lock <id>` commit; `red.log`, `hook.log` and `ci.log` under `shipcraft/output`: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **Must keep passing unchanged:** item 52 (`v1-52.*`; `precedence` puts a file case beside a group and expects `group-failed`), item 81 (`v1-81.*`), item 53 (`v1-53.*`), item 46 (`red --redo`), item 159 (`red --replace`), items 60, 65 and 66 and item 55 but for the case below (the narrowed run), items 98 and 136 (controls and their notice), item 165 (each run's step), item 166 (`v1-166.repro` and `precedence-control`: nextest reports whose class is a file's path and whose test has its own name lock as today), items 38, 45 and 80 (`red`'s row, checks and install), item 30 (`suite-without-tests`), item 168 (`v1-168.*`, item 168's shape keeps its last condition in `ci`), item 169 (`v1-169.*`), items 51, 71, 132, 154 and 167 (real or canned vitest), item 146 (`v1-146.red-stub`: how `Next` is routed), items 139 and 149, items 116 to 119 (every file they cap stays at most 600 lines).
- **Changes:** `v1-55.error` on vitest (`acceptance/lib/item55.sh`), whose file throws at its top level and which expects `red` to lock it "as today". It now expects exit 1, the selection notice on stdout as before, no lock, and a row with code `file-failed`, `selection` `changed` and `fallback` null. Its pytest half stays. The RED edits it, its comment, and the sentences in `acceptance/pontos/55.md` and `52.md` that say such a file is locked. No other case changes (517 cases run against a prototype).
- **The version:** 2.104.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- `docs/spec.md`: a link to this item right after item 52's; `file-failed` in `red`'s row of the commands table, after `group-failed`, and in the codes table. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item170.sh`, ids `v1-170.<name>`. Real vitest comes from the packages and cache item 168's cases use, in plain JavaScript with no `check`; the rest is a case-owned command that writes canned JUnit. No commit skips or disables a hook, in fixtures too. About 17, and `v1-55.error`:
- **reproduction first**, `real-missing`: `init`'s vitest command, a new test file that imports a module that does not exist. On main `red` locks the file's own id. After: exit 1, the three lines of point 2 with the Node stub sentence and the one id, code `file-failed`, no lock; then, with a stub in the tree, `red` locks `test/neu.test.js::neu`, and the RED commit and the GREEN commit pass and the lock closes. The first `red` is narrowed (`selection` `changed`, one selected file, no fallback), since vitest reports a case of that file (1);
- `real-top`: four files, a failed top-level `expect`, a throwing top-level `beforeAll`, a throwing top-level `afterAll` beside a failing test, and a file with no test: one refusal, the list cut after three (1);
- `real-old` (control): the base holds a broken file the RED does not touch, and the RED changes a test file and `.shipcraft.toml`, so every suite runs: its row says `selection` `all`; the lock's `failing_at_red` is its own test alone, the old file's case is in neither `cases` nor `failing_at_red`, a passing test of the changed file is a control (item 98), and item 81's line names the old case (1);
- `mixed`: a good failing test beside a file case: refused, only the file case is named, no lock, and no second run: both files are changed and map, so the first run is narrowed and stands (`SHIPCRAFT_STEP` `red-narrowed`), and the command records exactly that one run and none with `red` (1);
- `all`: `real-old`'s layout, canned, with `--all`: refused, naming the old file, `<all>` in `Next` (1);
- `project-name`: `name` is the end of `classname` after a `/` (1); `prefix`: two suites, the ids with their prefix, byte order (1); `repeated`: the same id also passes once (1);
- controls, each locks as today: `real-dynamic` (a dynamic `import()` inside a test), `other-suite` (`classname` is not the parent suite's name), `not-a-tail` (`name` ends the path but not after a `/`), `not-a-file` (suite name, `classname` and `name` are `adder`, and no such file) (4);
- `redo`: a committed good RED whose file then stops loading, its old case still reported by a second file so that `redo-drops-case` does not come first: `file-failed`, the lock's bytes unchanged, `--redo` in `Next` (1); `redo-held`: a lock that holds the file case, the file still broken: `Next` says `--replace`, or a new branch (1); `replace`: that same lock, `red --replace` with the file broken is refused with the old lock unchanged, and with the module in the tree it locks the test (1). In both, `red` writes that lock from a canned report whose parent `<testsuite>` has another name (`other-suite`'s shape), it is committed through the hook, and then the report gets the suite's real name;
- `order`: `suite-without-tests` comes first when the suite's globs match no file (1);
- `docs`: the version, the link, the commands row and the codes row (1).
