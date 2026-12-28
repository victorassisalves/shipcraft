# `ci` says when a suite ran no test, instead of "fix the code" (item 168)

Found by POC-051's rerun on 2.101.0 (2026-12-27). On excalidraw the six suites `init` had written ran no test: every test file failed to load, because the suites' root was wrong. The first `shipcraft ci` refused `suite-red`: "the suite fails at HEAD and there is no open cycle ... fix the code, or open the new test cycle". Neither step helps, and the adopter lost the time to find that the fault was in `.shipcraft.toml`. Item 167 stops `init` from writing such suites in one layout; a hand-written config, another layout or a later change still gets there.

**A feature: 2.103.0.** The verdict does not change (`ci` refused before and refuses now, with the same code). Only the text does. `red` runs without `--fix`.

**What the runners write** (measured 2026-12-28: vitest 2.1.9, 3.2.7, 4.1.12 and 5.1.2, pytest 9.2, gotestsum on Go 1.27) for a test file, or a Go package, that did not load:
- vitest: `<testsuite name="test/a.test.ts" ...><testcase classname="test/a.test.ts" name="test/a.test.ts" time="0"><failure message="Failed to load url ..." type="Error">`. With workspaces or `test.projects` run from the root, suite name and `classname` are `packages/a/test/a.test.ts` and `name` is `test/a.test.ts`. A file that holds no test is written the same way. So is a file whose check failed outside any test (a top-level `expect`, a typecheck suite), with `AssertionError` or `TypeCheckError` in the failure: that file did load.
- pytest: `<testcase classname="" name="tests.test_b" time="0.000"><error message="collection failure">`; with `--junit-prefix=pk`, `classname` is `pk`. By default one module that does not import stops the whole run, so the report holds only that module and none of the healthy ones.
- gotestsum: `<testcase classname="" name="TestMain" time="0.000000"><failure message="Failed" type="">FAIL&#x9;ex.com/m/a [build failed]&#xA;</failure>`; `[setup failed]` when an import is missing. `shipcraft red` locks such a case, so in Go this can also be a new test that was never locked.
- jest-junit writes nothing for such a file, so nothing in the report tells it (known limits).

1. **A suite that ran no test.** The input is the suite's own report as `shipcraft` reads any JUnit (same parser, XML decoded; an unreadable report is `no-report`, as today). Every `<testcase>` element counts by itself, before a repeated id is merged into its worst outcome. A **load failure** is a `<testcase>` in one of these three shapes, whatever the suite's command:
   - it has a `<failure>` and no `<error>`; its `classname` is not empty and is the `name` of its parent `<testsuite>`; its `name` is not empty and is that text or its end after a `/`; and no `<failure>` of it has a `type`, or a text (leading spaces dropped), that starts with `AssertionError` or `TypeCheckError`;
   - it has an `<error>` whose `message` is exactly `collection failure`;
   - its `name` is `TestMain`, and the last line of its `<failure>` text that is not blank starts with `FAIL` and a tab and ends with ` [build failed]` or ` [setup failed]`.

   The text of a `<failure>` is all the text inside it, CDATA included, joined in document order; "leading spaces" and "blank" mean Unicode white space, and lines end at `\n`, a `\r` before it dropped. A failure with no text has none of these beginnings or endings.

   A suite **ran no test** when its report holds at least one `<testcase>` and every one is a load failure. One case of any other kind (passed, skipped, failed in a test, a failed hook or fixture) is enough for it not to be such a suite: in doubt, today's text.
2. **What `ci` prints.** Where `ci` refuses `suite-red` today (the report at HEAD is not green and no cycle is open), and at least one suite ran no test, the refusal is, on the same stream, with exit 1, these three lines (`Next` is one line):

   ```
   shipcraft refused: there is no open cycle, and <n> suite(s) ran no test at HEAD: <list>
   Why: every test file they reported failed to load or holds no test, so nothing was tested; the cause is one of those files, code they load, or the suite's root or command
   Next: run the suite's command in its root and read the first error, then fix the file it names, or <keys> in .shipcraft.toml; a new test starts with `shipcraft red`<base><copy>
   ```

   - `<list>` is each such suite as `<name> (root <root>)`, in the config's order, cut after three as other refusals cut lists (`a, b, c and 2 more`). `<name>` is the suite's name as other refusals show it (its root when it has no name), `<root>` its root as shown (`.` for the project's root). In both, each control character, U+2028 and U+2029 is written as Rust's `escape_default` writes it (a tab is `\t`), as `red` does in its lists; everything else as is.
   - `<keys>` is `` `root` or `command` `` when the config that judges has `[[suite]]` tables, named or not, and `` `test_command` `` when it uses the top-level keys, which have no root.
   - `<base>` is empty, or, when the base's config judges the range, `; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base`.
   - `<copy>` is empty, or, when the suites ran on a copy (a dirty tree), `; CI judged a copy of HEAD, without your uncommitted files`.
   - `shipcraft red` in `Next` is routed as every refusal's `Next` is (item 146): `npx -- shipcraft red` in a project that installs it, `pnpm exec shipcraft red` under pnpm. The row's `reason` holds no command.
   - When another suite also fails in a test, this text still comes first: it names only the suites that ran nothing, and the next `ci` judges the rest.
   - The row keeps its code, `suite-red`, and its `failed` and `failed_count` over every failing case of every suite (item 97); only `reason` follows the new first line (without `shipcraft refused: `). So `report`'s `reds` (items 109 and 123) count it as today.

   Otherwise the `suite-red` refusal is today's, byte for byte.

**Measure and revert.**
- **Metric:** over the next 5 `suite-red` rows whose `reason` is the new one, 0 were a failure inside a test, and each was fixed by a step `Next` names.
- **Revert:** a release drops the new text; rows stay valid.

**Known limits.**
- jest: `jest-junit` leaves a file that does not load out of its report, so `ci` does not see it at all. That is a wrong pass, not a wrong text, and is its own item.
- A suite whose report holds no case passes, as today (a runner set to pass with no tests).
- A failed `beforeAll`, a failed fixture, vitest's `unhandled errors` and a runner not listed above keep today's text.
- pytest: one module that does not import gets the new text even with healthy modules beside it, since pytest reports only that one. The text holds: nothing was tested, and the file is what to fix.
- A wrong `root` already on the base: the PR that corrects it is still judged by the base's config and refused (item 1, rule 3). `Next` says so; the way in is the project's own, and changing the rule is another item.
- vitest: a `classnameTemplate` in the reporter hides the shape, and a real test named as the end of its file's path, failing with an error that is not an assertion, in a suite where every case is so, reads as a load failure.

**Current behavior** on the paths this item touches, each marked keep or change:
- `ci`'s order: base and HEAD resolved, HEAD's config, item 128's line, the per-commit checks, `suite_checks` and docs-only exits, `build-dirty-tree`, `[build]`, checks and suites, each lock's verdict, `suite-red`, the closing lines: keep. Change: the three lines of `suite-red`, only as point 2 says.
- An open cycle at HEAD: `ci` does not judge the rest of the suite, so a suite that ran no test is not named: keep. A lock whose cases are missing refuses `case-missing` first: keep.
- `no-report` (no report, an unreadable one, a failing `check`), a green or empty report, exit codes, streams, item 149's cut and both runner streams on stderr, the temporary report and its best-effort removal: keep.
- `red`, the hook, `close`, `status`, `pr`'s own rows and statuses (`ci-refused`), `report`: keep. `pr` with `ci = "local"` ends with `PR #<n> is not ready: CI refused: <reason>` and records it, so both carry the new first line; its summary comment and its status description hold no reason and stay as they are. By then it has fetched, pushed the branch and created or updated the PR; it frees its CI slot, publishes `shipcraft/ci` as failure, skips the review, posts the summary and undoes nothing: keep.
- The verdict comes from the report, not from the runner's exit status: keep.
- Standing effects a case may meet: a row in `.git/shipcraft/runs.jsonl` per hook (every commit, setup commits too), `red`, `ci` and `pr` run, and one per lock `close` closes, none when it closes nothing, best effort; the lock `red` writes and `init`'s `.gitkeep`; the post-commit hook's own `chore(shipcraft): close lock <id>` commit when a commit's locked cases pass; `red.log`, `hook.log`, `ci.log` under `shipcraft/output`; the caller's `TMPDIR` for suites, checks and `[build]`; suites run in the tree when it is clean, on a copy (removed after) when it is dirty and there is no `[build]`; `[build]`'s output left in the tree: keep. A case that counts rows takes its baseline after the setup commits.

**Touches.** Read first:
- **The version:** 2.103.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- **Must keep passing unchanged:** items 97 (`v1-97.*`, the refusal byte for byte, the row's fields; its group failure), 43, 81, 33, 19, 112 (`suite-red` through `ci` and `pr`), 109, 120 and 123 (`reds`), 149 (the output cut before a refusal), 59 (`case-missing`), 62, 40 and 128 (`ci`'s other endings), 45 and 134 (`no-report`), 52 (group failures), 167 (its reading of a try is its own and does not change), 116 to 119 (every file they cap stays at most 600 lines). Also: item 146's (`v1-146.red-stub`, `machine-red`, `snapshot`, `ci-names`: how `Next` is routed), item 128's (`v1-128.ci-first`, `ci-pr`, `ci-suite-fails`: its line comes before a refusal), `v1-10.1-execucoes-jsonl` (the row's schema), `v1-38.pr-publication-refused`, `v1-3.2-ci-falha-sem-revisao`, `v1-3.2-ci-local-publica-status` (`pr` after a failed CI), `v1-22.ambiente-ci`, `ambiente-verifica`, `ambiente-build` (the environment of the commands). Those items' fake reports write `<testcase name="contract"><failure/>` with no `classname`, which is no load failure.
- `docs/spec.md`: the link in the list of `ci` items after item 97's, section 2's sentence on `ci`, the `suite-red` row of the codes table, section 11's version. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item168.sh`, ids `v1-168.<name>`. A case-owned suite command writes canned JUnit in the shapes above; one case per runner uses the real one the battery already has. No commit skips or disables a hook, in fixtures too. About 18:
- **reproduction first**, `real-vitest`: two `[[suite]]` vitest suites whose vitest config names a setup file that does not exist: on main `ci` prints "the suite fails at HEAD"; after, the new lines with both suites (1); `real-pytest`: one module that does not import beside two healthy ones, top-level keys (1); `real-go`: every package fails to build, in a config with no `check`, because `init`'s `go vet ./...` fails first and refuses `no-report` (1);
- the row: code `suite-red`, `failed`, `failed_count`, `reason` (1); one, three and four suites in the list, a `[[suite]]` with no name shown by its root, and a name with a tab written `\t` (2);
- `Next`: `root` or `command` against `test_command`; a first install (item 128's line about the base on stdout, before `commit(s) checked`, and no `<base>`) and a base with the config; a dirty tree (`<copy>`), alone and with `<base>` (3);
- one suite ran nothing and another fails in a test: the new text names only the first, `failed` holds both (1);
- the other positive shapes, one table: a project path in vitest (`classname` `packages/a/test/a.test.ts`, `name` `test/a.test.ts`), a pytest `classname` `pk`, Go's `[setup failed]` after other output and a `classname` of `.` (1);
- not such a suite, today's text byte for byte (controls, 2 cases over tables): a load failure beside a passing case; beside a skipped one; the same id reported first as a load failure and then passing; `classname` and `name` equal under another `<testsuite>` name; a `<failure type="AssertionError">` and a text starting `TypeCheckError` in the vitest shape; a pytest `error` with another message; a `TestMain` whose marker is in the middle of its output and whose last line is `FAIL<tab>ex.com/m/a<tab>0.140s`; a group failure;
- an empty report passes with `CI ok` (control) (1);
- an open cycle at HEAD: suite `api` reports its locked case, still failing, and suite `web` only a load failure: `ci` ends `CI ok`, exit 0, with neither text (control) (1);
- `pr` with `ci = "local"`: its last refusal and the `pr` row's `reason` are `PR #<n> is not ready: CI refused: <new first line>`; the branch and the PR stay published, the review is skipped, the summary comment has no reason (1);
- a project install (`node_modules/.bin/shipcraft`): `Next` says `npx -- shipcraft red` (1);
- docs: the link, the table row, 2.103.0 (static) (1).
