# A `suite-red` row names the failing cases (item 97)

When `shipcraft ci` refuses `suite-red`, its run-log row says only "the suite fails at HEAD and there is no open cycle". POC-037 (shipcraft-v2 `poc/037-flake-or-real-red`, 2026-11-08) read the 45 `suite-red` rows of the two Draken repositories: 17 were followed by a green CI on the same commit with no new commit (flaky, 104 min of CI), and none of the 45 rows names a failing case, so a flaky red cannot be told from a real one, or rerun, after the fact. Victor's decision (2026-11-08, "Sim, medir adiante"): measure from now on. This item only records; it changes no verdict.

1. **The change.** A `ci` row whose `code` is `suite-red` gains two fields:
   - `failed`: the ids of the cases that failed at HEAD, written as `failing_at_red` writes them (with their suite prefix), in byte order, at most 50;
   - `failed_count`: how many cases failed at HEAD in all, an integer that can be above 50.

   - **Where they come from.** Only from the combined report `ci` already read to reach its verdict, in memory: no file is reopened, no command rerun, and a failure to read a report stays what it is today (`no-report`, with neither field).
   - **Which cases.** A failed case is one whose outcome in that report is neither passed nor skipped: failures and errors alike, exactly the cases that make the suite not green. Ids are the distinct ids of the combined report, after today's merging of a repeated id into its worst outcome; a repeated testcase counts once. A group failure (item 52) counts once, under the id the parser gives it.
   - **Spelling and order.** Each id is spelled as `failing_at_red` spells ids: with the suite prefix of a named suite (`api:tests.test_value::test_value`), and none for the top-level unnamed suite (`tests.test_value::test_value`). All suites' failed ids together are sorted in byte order of the full id; `failed` is the first 50, and `failed_count` counts all of them before the cut.
   - **JSON types.** `failed` is always an array of strings (one id at least, since the suite is red); `failed_count` is an integer.

   The fields are written wherever `ci` refuses `suite-red`: `shipcraft ci` run by hand or in a workflow, and the CI that `shipcraft pr` runs with `ci = "local"`.
2. **What does not change.**
   - The refusal itself: its code, its printed lines, its `reason` field, its exit code and where it is judged.
   - Every other row: a `ci` row that passes, or refuses with any other code, or ends in an error, has neither field; `hook`, `red`, `close`, `pr`, `review` and `merge` rows are written as today.
   - `shipcraft pr`'s summary does not read the new fields; `report` reads them from item 109 on (its `reds` line, section 5).
   - The lock format and every command's output.
3. **Current behavior** on the paths this item touches (rule 14):
   - `ci`'s order of checks and its refusals (`lock-not-closed`, `case-broke`, `no-report`, the build and `check` refusals, `suite-red`): keep.
   - The `ci` row's other fields (`docs_only`, `suite_in_checks`, `lock`, `locks`, `reason`, `secs`, `at`, `branch`, `commit`): keep, on every `ci` row.
   - Recording is best effort: a failed append changes no exit code. Keep.
   - How suites run and are read: each run's temporary report path (`shipcraft-junit-<pid>-<nanos>.xml`), the best-effort deletion of a report after it is read, both runner output streams forwarded to stderr, and the verdict taken from the report, not from the runner's exit status (a runner that writes failing JUnit and exits 0 still gives `suite-red`). Keep.
   - `shipcraft pr` with `ci = "local"` and a red suite: it has already fetched, pushed and created or updated the PR; it releases its CI slot, publishes `shipcraft/ci` as failure, skips the review, posts its summary and records its own `pr` refusal (`ci-refused`). None of this is undone. A local CI that times out records its `ci` error row (`timed-out`) from the parent. Keep; the `pr` row and the timeout row have neither new field.
   - The standing effects the spec-review brief lists: keep.
4. **Touches.**
   - **Assertions that change, and nothing else:** the version: 2.46.0 in section 11, `v1-62.version` and the other version cases item 69 lists. No existing assertion on a `ci` row's keys changes: the exact key sets of `v1-59.*` are on `case-missing` rows, and the `suite-red` cases below do not forbid extra fields.
   - **Must keep passing unchanged:** `v1-59.ci`, `v1-59.ci-mixed`, `v1-59.ci-present`, `v1-59.ci-unreadable`, `v1-59.ci-bad-config`, `v1-59.ci-longest`, `v1-59.ci-remedy`, `v1-59.files-many` (exact key sets of other `ci` rows); item 43's `suite-red` cases (`acceptance/lib/item43.sh`); item 81's case that CI catches an excluded failure (`acceptance/lib/item81.sh`); item 40's `docs_only` cases; item 62's `suite_in_checks` cases; item 52's group-failure cases; `v1-10.1-execucoes-jsonl`; `v1-38.ci-config-locks`, `v1-38.ci-config-locks-many`, `v1-38.append-failure`; `v1-3.2-ci-local-publica-status`, `v1-3.2-ci-falha-sem-revisao`.
   - **New cases:** a suite with one failing case at HEAD and no open cycle: the `suite-red` row has `failed` with that one id (suite prefix included) and `failed_count` 1; two suites, each with failing cases: both suites' ids, in byte order; 51 failing cases: `failed` holds the first 50 in byte order and `failed_count` is 51; a group failure: its group id, counted once; the same id reported twice (failing, then passing, as a retry reporter writes it): counted once, as failed; a failure and an error in two suites: both, merged in one byte order; a runner that writes failing JUnit and exits 0: both fields; the same failure through `shipcraft pr` with `ci = "local"`: the `ci` row has both fields; a passing `ci`, a `no-report`, a `lock-not-closed` and an error row: neither field; the printed refusal byte for byte as before.
5. **Measure and revert.**
   - **Metric:** over the next 10 `suite-red` rows in this repository's and adopters' logs (once they run 2.47), 10 of 10 carry `failed` with at least one id and the right `failed_count`. POC-037 then classifies them by a rerun of exactly those cases on the same commit; a row with `failed_count` above 50 is classified only for the cases it lists and marked incomplete, never called flaky as a whole.
   - **Revert:** a release drops the two fields; rows without them stay valid for every reader.
6. **Known limits.** Only a suite that wrote its report gets ids: a `no-report` row stays as it is. Above 50 failures the list is cut (the count is not). The ids say which cases failed, not why.
