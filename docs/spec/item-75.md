# Fix data in the lock (item 75)

DORA's change failure rate and time to recover need two facts per item: whether it fixes behavior a release already shipped, when the defect was first reported, and which release shipped it. Our private `metrics/item-times.tsv` holds them as hand-typed `kind` and `reported_at` columns, which an adopter does not have and which are often approximate. Victor's decision (2026-10-31): record them where the cycle starts, in the lock, for every RED, so no data is lost from here on. Item 76's `report` reads them. The release that introduced a defect is given by the RED, from the spec's wrong-verdict note (`--fixes-release`). Finding it by running the tests against earlier tags is a separate, parked item (77): its spec review (2026-10-31) showed it needs decisions this item does not take, such as which locked files are tests, how a tag's dependencies are prepared, and which release series counts.

1. **`red --fix [--reported-at <time>] [--fixes-release <tag>]`.**
   - **The options.** `shipcraft red` accepts `--fix`, and `--reported-at <time>` and `--fixes-release <tag>` only together with `--fix`; each at most once, in any order with today's `--base` and `--all`. `--redo` takes none of them: a redo keeps the lock's own fix fields. `<tag>` is `v` followed by `X.Y.Z`, each part a decimal number without leading zeros (`v2.25.0`); it is recorded as given, and its existence is not checked. A repeated option, `--reported-at` or `--fixes-release` without `--fix`, any of the three with `--redo`, a missing value, or a value outside the grammar below take today's invalid-arguments path (`shipcraft: error: invalid arguments: ...` with the usage, exit 2), before anything runs, is written or is logged.
   - **The time grammar.** `<time>` is `YYYY-MM-DDTHH:MM` or `YYYY-MM-DDTHH:MM:SS`, then `Z` or `+HH:MM` or `-HH:MM`. It is ASCII digits only, with an uppercase `T` and `Z`. It must be a real calendar date (leap years by the Gregorian rule), with hours 00–23, minutes 00–59, seconds 00–59 and offset hours 00–23. There are no fractional seconds and no leap second, and `-00:00` is accepted like `+00:00`. This is Shipcraft's own grammar, close to RFC 3339 (which requires seconds), and the same check reads it back from a lock.
   - **Lock format 4.** Every `red` now writes a format 4 lock: format 3's fields and rules, plus, after `failing_at_red` and before `seal`, in this order:
     - `kind`: `"fix"` with `--fix`, else `"feature"`;
     - `reported_at`: the `<time>` exactly as given, or `null`;
     - `fixes_release`: the `<tag>` exactly as given, or `null`.

     A `feature` lock has `reported_at` and `fixes_release` both `null`. The seal covers the three fields like every other field, in that fixed order.
   - **Judging, closing and redoing.** A format 4 lock is judged, closed and redone like a format 3 lock. Closing (`close`, and `check` when it closes) changes only `state` and `seal`. `red --redo` on a format 4 lock writes format 4 with the same three fields. `red --redo` on a format 2 or 3 lock writes format 3, exactly as today's binary does (it already upgrades format 2 to format 3, item 46), with no fix field: a cycle opened before this item keeps an unknown kind and is never guessed as a feature. This supersedes item 46's "the current format" only for those legacy locks.
   - **Reading.** This binary reads formats 2, 3 and 4, each lock by its own `format`.
     - In format 4, `kind` must be `"feature"` or `"fix"`; `reported_at` `null` or a string the grammar above accepts; `fixes_release` `null` or a string the tag syntax above accepts; and both are `null` when `kind` is `"feature"`. A missing field, another value, or a key that format 4 does not name makes it not a valid lock, in the same way as a lock whose seal is broken: every reader handles it exactly as it handles such a lock today, so the hook and CI refuse it as `lock-edited`, while `red`, `status` and `init` treat it as they treat a hand-edited lock now.
     - A format 2 or 3 lock that holds a `kind`, `reported_at` or `fixes_release` key, even `null`, is not a valid lock in the same way. Formats 2 and 3 carry no kind: readers that need one (item 76) treat it as unknown. Their other reading rules are unchanged.
     - An older binary refuses a format 4 lock with `lock-format`, as item 43 says for format 3. Binaries up to 2.30 word that refusal as "only knows formats 2 and 3" with a Next to rerun `red`; that text cannot change, so the 2.31.0 release notes say that every lock it writes needs Shipcraft 2.31 or newer and that a team upgrades its pinned version together.
     - From this item on, a lock whose format is above the highest this binary knows is refused `lock-format` with: `lock <path> needs a newer shipcraft (format <n>; this one knows formats 2 to 4)`, Why `a lock written by a newer shipcraft cannot be judged by an older one`, and Next `upgrade shipcraft to the version the project pins (package.json, or shipcraft_min), then run the command again`. A format that is not a positive integer, or below 2, keeps today's wording.
   - **The run log.** Every `red` row of a non-redo invocation, passed or refused, carries `kind` (`"fix"` with `--fix`, else `"feature"`), `reported_at` and `fixes_release` (as given, or `null`). An invocation refused as invalid arguments writes no row, as today. `--redo` rows carry none of them.
2. **The block.** The current variants of item 74's block gain one line, right after the line that starts `- A behavior change: write the failing test first`. In the machine variant:

   ``- When the change fixes behavior a release already shipped, the RED runs `shipcraft red --fix`, with `--reported-at <time>` when the time the defect was first reported is known (for example `2026-10-31T00:36-03:00`) and `--fixes-release <tag>` when the release that shipped it is known (for example `v2.25.0`), so the lock records them.``

   One line ending with `\n`; `<time>` is literal text. The local variant is built by item 61's rule, so it reads `npx -- shipcraft red --fix` there. Item 74's block joins the known blocks: both variants, exactly as `init` writes them at item 74's merge (`f4220f1`, version 2.30.0). `init` upgrades it, and the older known blocks stay known and upgrade to the new block.
3. **Current behavior** on the paths this item touches (rule 14):
   - `red` without `--fix`: its runs, narrowing (items 55, 65, 66), refusals and output (with the GREEN guidance as its last stdout line, item 64), row and exit codes: keep. Its lock: change, from format 3 to format 4 with `kind: "feature"`.
   - `red`'s options parser and its invalid-arguments path: keep, with the two new options.
   - Reading formats 2 and 3, the seal, `lock-format` (its wording for a format above the known ones: change, as point 1 says), `lock-edited`, closing (only `state` and `seal`), `red --redo` (item 46) and its refusals: keep, extended to format 4 as point 1 says.
   - The hook and `check`: keep, extended to format 4 like format 3. This covers the per-worktree close mark (an old one removed, `mark-failed` when it cannot be written, a new one for a passing lock), a `check` that writes and stages a closed lock, and the warnings for a lock outside the commit or ignored by git.
   - `close`: keep, extended to format 4 like format 3. It can exit 0 without closing and keep the mark for a retry, or move HEAD and then report a failed index or tree update. It keeps a working-tree lock edited since judging.
   - `ci`, `pr`, `review` and `merge`: keep; they read a format 4 lock like a format 3 one, including the docs-only shortcut an open lock prevents (item 40), a closed lock admitted only through a proved squash (item 42), and suite checks (item 62).
   - `status`: keep. It prints the layers, roles and hook lines before it reads the locks; an unknown format refuses after them; lock JSON that does not parse is listed as open, with exit 0; a lock folder it cannot read exits 2. It runs no project command, writes no file and logs no row.
   - `init`'s duplicate-integration refusal, which adds "close the open lock" when HEAD's lock is open or unreadable: keep.
   - `shipcraft report` (item 38): keep; the two new `red` row fields are extra keys it does not read.
   - The standing effects the spec-review brief lists: keep.
   - `init`'s block handling: keep, with point 2's new line and known block.
4. **Touches.**
   - **Assertions that change, and nothing else:** the expected current block text, which gains point 2's line, wherever an earlier case builds it. That is item 61's `v1-61.block` and `v1-61.local-block`, item 68's block, upgrade and legacy cases, item 70's block and upgrade cases, and item 74's block, append, upgrade, brief-fails, write-fails and write-partial cases, with their `pontos`. It also covers the structural checks of `item70.sh` and `item74.sh`, which now also remove this item's line. Historical fixture bytes and the mode, prefix and suffix checks stay.
   - **Assertions that change, for the new lock and row shape, and nothing else in them:**
     - `v1-9.2-formato-da-trava`: the generated lock's format becomes 4. Its legacy and unknown-format refusal checks stay.
     - item 43's helper `i43_json` and the cases that use it (`v1-43.*`): a lock this binary writes is format 4, with a seal over the nine fields. A fixture built to be format 2 or 3 is built without the three new keys, so each digest or seal refusal is still caused by what the case is testing.
     - item 46's `draken`, `lists` and `log-fails` (through `i43_json`) and `passes-hook`, whose hand reseal now covers the nine fields, keeping its `red-already-passes` refusal.
     - item 59's `state()` and `event()` key sets (`v1-59.files*`, `v1-59.suites*`, `v1-59.stderr-closed`, `v1-59.ci*`) gain exactly the three new keys on a non-redo `red` lock and row.
     - item 65's exact non-redo `red` row key set (`v1-65.*`) and item 66's exact non-redo row and lock shapes (`v1-66.*`) gain exactly the three new keys with their values.

     Redo row shapes, selection, hashes, case counts, refusal precedence and row counts stay as they are.
   - **The version:** 2.31.0 in §11, `v1-62.version` and the other version cases item 69 lists.
   - **Must keep passing unchanged:**
     - `v1-30.2-antiga-hook` and `v1-30.2-antiga-ci`, and every assertion of the cases above other than the shapes named there;
     - item 53's second run (`v1-53.*`), item 55's and 60's `red` cases, and every other item 46 case;
     - item 64's `red-unset`, `red-set`, `redo-unset`, `redo-set` and `red-log-fails`, where the GREEN guidance stays the last stdout line;
     - item 17's close-mark cases (`v1-17.recusa-limpa-marca`, `marca-falha`, `worktree`, `index-lock`, `pos-ref-falha`), item 49's `post`, `retry` and `post-ref-failure`, and item 28's `msg-gitignore`, `msg-info`, `msg-global` and `msg-only-ignorado`;
     - `v1-20.trava`, `v1-40.trava-aberta`, item 42's `closed-ok`, `closed-no-review-waived`, `closed-no-ci`, `closed-no-review`, `closed-waiver-no-ci`, `closed-direct`, `closed-offline`, and item 62's `ci-open` and `ci-sealed`;
     - item 38's report cases (`v1-38.*`) and item 10's run-log check (`v1-10.1-execucoes-jsonl`), which accept extra row keys;
     - every other `v1-61.*`, `v1-68.*`, `v1-70.*` and `v1-74.*` case.
   - **New cases** include:
     - a format 4 lock written by plain `red` (`kind: "feature"`) and by `red --fix`, with and without `--reported-at` and `--fixes-release`, then read, judged, closed and redone by this binary;
     - a format 3 lock and a format 2 lock opened before this item, each redone by this binary into format 3, with no fix field;
     - the new `lock-format` wording for a format 5 lock;
     - the grammar's boundaries;
     - a format 4 lock with a missing, wrong-typed or extra key refused `lock-edited`, and a format 3 lock holding `kind` refused the same way;
     - the `red` row fields on a passed and on a refused `--fix` run.
5. **Measure and revert.**
   - **Metric:** every lock written from 2.31.0 on carries `kind`; of our own next 5 fix items, at least 4 also carry `reported_at` and `fixes_release`, with no hand-typed TSV value needed for item 76's report.
   - **Revert:** a release where `red` writes format 3 again and `--fix` is an invalid argument. Locks already written in format 4 stay readable.
6. **Known limits.**
   - Nothing checks that a `--fix` item really fixes a shipped defect, that `reported_at` is true, or that `fixes_release` names a real tag; they are the RED's statement, sealed in the lock.
   - A team must upgrade together: a binary older than 2.31 refuses every new lock (`lock-format`), with its old wording.
   - Locks written before this item carry no fix data; item 76 counts them as missing data, never as features.
   - Only the `red --redo` command keeps the fix fields. The hook and CI do not check that a redo commit's lock keeps them: a hand-generated lock that drops or changes them is judged by item 46's rules alone.
