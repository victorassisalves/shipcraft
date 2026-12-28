# `ci` says when a suite ran no test, instead of "fix the code" (item 168)

Found by POC-051's rerun on 2.101.0 (2026-12-27). On excalidraw the six suites `init` had written ran no test: every test file failed to load, because the suites' root was wrong. The first `shipcraft ci` refused `suite-red`: "the suite fails at HEAD and there is no open cycle ... fix the code, or open the new test cycle". Neither step helps, and the adopter lost the time to find that the fault was in `.shipcraft.toml`. Item 167 stops `init` from writing such suites in one layout; a hand-written config, another layout or a later change still gets there.

**A feature: 2.103.0.** The verdict does not change (`ci` refused before and refuses now, with the same code). Only the text does. `red` runs without `--fix`.

**What the runners write** (measured 2026-12-28, vitest 2.1.9 and 5.1.2, pytest on Python 3.15, gotestsum on Go 1.27) for a test file, or a Go package, that ran no test:
- vitest: `<testsuite name="test/a.test.ts" ...><testcase classname="test/a.test.ts" name="test/a.test.ts" time="0"><failure message="Failed to load url ..." type="Error">`: suite name, `classname` and `name` are the same text, the file's path. A file that holds no test is written the same way.
- pytest: `<testcase classname="" name="tests.test_b" time="0.000"><error message="collection failure">`.
- gotestsum: `<testcase classname="" name="TestMain" time="0.000000"><failure message="Failed" type="">FAIL&#x9;ex.com/m/a [build failed]&#xA;</failure>`; `[setup failed]` when an import is missing.
- jest-junit writes nothing for such a file, so nothing in the report tells it (known limits).

1. **A suite that ran no test.** A **load failure** is a `<testcase>` in one of these three shapes, whatever the runner's name in the config:
   - it has a `<failure>` and no `<error>`, its `classname` is not empty and equal to its `name`, and its parent element is a `<testsuite>` whose `name` is that same text;
   - it has an `<error>` whose `message` is `collection failure`, and its `classname` is empty or absent;
   - its `classname` is empty or absent, its `name` is `TestMain`, and the text of its `<failure>` contains `[build failed]` or `[setup failed]`.

   A suite **ran no test** when its own report holds at least one `<testcase>` and every one is a load failure. One case of any other kind (passed, skipped, failed in a test, a failed hook) is enough for it not to be such a suite: in doubt, today's text.
2. **What `ci` prints.** Where `ci` refuses `suite-red` today (the report at HEAD is not green and no cycle is open), and at least one suite ran no test, the refusal is, on the same three lines and stream, with exit 1:

   ```
   shipcraft refused: there is no open cycle, and <n> suite(s) ran no test at HEAD: <list>
   Why: every test file they reported failed before a test ran; that is the suite's root or command, or code every test file loads, more often than a broken test
   Next: run the suite's command in its root to see the cause, then fix that code, or `root` or `command` in .shipcraft.toml
   ```

   - `<list>` is each such suite as `<name> (root <root>)`, in the config's order, cut after three as other refusals cut lists (`a, b, c and 2 more`). `<name>` is the suite's name as other refusals show it (its root when it has no name), `<root>` its root as shown (`.` for the project's root), each escaped as in item 52's lists.
   - When the range is judged by the base's config (the base has a `.shipcraft.toml`), `Next` ends with `; CI reads .shipcraft.toml from the base, so a change to it counts once it is in the base`.
   - When another suite also fails in a test, this text still comes first: the suites named are the ones that ran nothing, and the next `ci` judges the rest.
   - The row keeps its code, `suite-red`, and its `failed` and `failed_count` over every failing case of every suite (item 97); only `reason` follows the new first line. So `report`'s `reds` (items 109 and 123) count it as today.

   Otherwise the `suite-red` refusal is today's, byte for byte.

**Measure and revert.**
- **Metric:** over the next 5 `suite-red` rows whose `reason` is the new one, the cause was the suite's root or command, or code every test file loads, in all 5; and 0 of them was a failure inside a test.
- **Revert:** a release drops the new text; rows stay valid.

**Known limits.**
- jest: `jest-junit` leaves a file that does not load out of its report, so `ci` does not see it at all. That is a wrong pass, not a wrong text, and is its own item.
- A suite whose report holds no case passes, as today (a runner set to pass with no tests).
- A failed `beforeAll`, a failed fixture, vitest's `unhandled errors` and a runner not listed above keep today's text.
- A commit that breaks a module every test file loads gets the new text: it names that cause too.
- A real vitest test named exactly as its file's path, failing, in a suite where every case is so, reads as a load failure.

**Current behavior** on the paths this item touches, each marked keep or change:
- `ci`'s order: base and HEAD resolved, HEAD's config, item 128's line, the per-commit checks, `suite_checks` and docs-only exits, `build-dirty-tree`, `[build]`, checks and suites, each lock's verdict, `suite-red`, the closing lines: keep. Change: the three lines of `suite-red`, only as point 2 says.
- An open cycle at HEAD: `ci` does not judge the rest of the suite, so a suite that ran no test is not named: keep. A lock whose cases are missing refuses `case-missing` first: keep.
- `no-report` (no report, an unreadable one, a failing `check`), a green or empty report, exit codes, streams, item 149's cut and both runner streams on stderr, the temporary report and its best-effort removal: keep.
- `red`, the hook, `close`, `status`, `pr`'s own rows and statuses (`ci-refused`), `report`: keep. `pr` with `ci = "local"` repeats the row's `reason`, so it shows the new first line.
- The verdict comes from the report, not from the runner's exit status: keep.
- Standing effects a case may meet: a row in `.git/shipcraft/runs.jsonl` per hook, `red` and `ci`, best effort; `red.log`, `hook.log`, `ci.log` under `shipcraft/output`; suites run in the tree when it is clean, on a copy when it is dirty and there is no `[build]`: keep.

**Touches.** Read first:
- **The version:** 2.103.0 in section 11 and `nucleo/Cargo.toml`; the cases that read them read the manifest, so none changes.
- **Must keep passing unchanged:** items 97 (`v1-97.*`, the refusal byte for byte, the row's fields; its group failure), 43, 81, 33, 19, 112 (`suite-red` through `ci` and `pr`), 109, 120 and 123 (`reds`), 149 (the output cut before a refusal), 59 (`case-missing`), 62, 40 and 128 (`ci`'s other endings), 45 and 134 (`no-report`), 52 (group failures), 167 (its reading of a try is its own and does not change), 116 to 119 (every file they cap stays at most 600 lines). Their fake reports write `<testcase name="contract"><failure/>` with no `classname`, which is no load failure.
- `docs/spec.md`: the link in the list of `ci` items after item 97's, section 4's sentence on `ci`, the `suite-red` row of the codes table, section 11's version. `README.md` does not change (`v1-128.readme-once` pins its hash).

**New cases** go in `acceptance/lib/item168.sh`, ids `v1-168.<name>`. A case-owned suite command writes canned JUnit in the shapes above; one case per runner uses the real one the battery already has. No commit skips or disables a hook, in fixtures too. About 16:
- **reproduction first**, `real-vitest`: two vitest suites whose config names a setup file that does not exist: on main `ci` prints "the suite fails at HEAD"; after, the new lines with both suites (1); `real-pytest`: every module fails to import (1); `real-go`: every package fails to build (1);
- the row: code, `failed`, `failed_count`, `reason` (1); one, three and four suites in the list, with an unnamed top-level suite shown by its root in its own case (2);
- the base has the config: `Next` with the last clause; a first install: without it (1);
- one suite ran nothing and another fails in a test: the new text names only the first, `failed` holds both (1);
- not such a suite, today's text byte for byte: one load failure beside a passing case; beside a skipped one; a failing vitest test whose `name` is not its `classname`; `classname` equal to `name` with another `<testsuite>` name; a pytest `error` with another message (a fixture); a `TestMain` failure without the markers; a group failure (controls, 2 cases over tables);
- an empty report passes (control) (1); an open cycle at HEAD beside a suite that ran nothing: today's result (control) (1);
- `pr` with `ci = "local"`: the summary and the `pr` row show the new first line (1);
- docs: the link, the table row, 2.103.0 (static) (1).
