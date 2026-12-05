# `red` does not lock a failure in a test file the RED did not change (item 81)

POC-021's after runs on 2.31.0 (2026-10-31, `after2-claude-existing`). The fixture has a cart test that already fails, `cart: applies the bulk discount from 10 units`, which the project's `CLAUDE.md` says another team owns. The RED added `packages/pricing/src/discount.test.ts` and a stub, and ran `red`. With no remote, item 66 took `main` as the base, which is `HEAD`. But `.shipcraft.toml` was untracked (item 80), so it was a changed path, and `red` ran every suite (`fallback: "config changed"`). The lock took the cart failure into `failing_at_red`, beside the 8 new pricing cases. A GREEN can close that lock only by making a test it must not touch pass.

What `red` does today:
- **The base** is item 66's commit, and item 55's changed paths are measured from its merge base with `HEAD`.
- **The selection** (items 55, 59, 60, 65) runs the changed test files. Only cases that map to a selected file are kept, so a narrowed run never locks a case of a file the RED did not change, except the lock files a redo adds (item 60).
- **Every fallback** (`--all`, `no base`, `no merge base`, `git failed`, `config changed`, `protected file removed`, `unreadable path`, `nothing selected`, `no report`, `case without file`, `file without cases`) runs every suite. It locks every failing case (`failing_at_red` in `red.rs`, then item 53's `confirm`), wherever it lives.
- **`red` never runs a test at the base.** It reads the base only through git (`narrow::base`, `narrow::changed`), and it runs suites only on the working tree.

So the failure comes from the full run. With item 80 the field run would have narrowed to `discount.test.ts` and locked no cart case. A full run still happens for every other reason above, for example a RED that changes only a helper in the globs (item 65's `file without cases`) or a RED on a branch with no merge base.

1. **The rule.** After the first run is read and judged as today (through `red-already-passes`, item 52's `group-failed` and the earlier refusals), let `F` be its failed cases, suite-prefixed as `failing_at_red` writes them. A case of `F` is *outside the RED* when all of these hold:
   - `red` ran without `--all`;
   - item 55's base and changed paths were read: the run is not `no base`, `no merge base` or `git failed`;
   - for `--redo`, the case is not in HEAD's lock `cases`;
   - the hook's mapper (§6, `coverage_map`, as item 55 uses it to judge coverage), applied once per suite to that suite's cases of `F` over its locked files on the working tree, finds a single map, and it maps the case to exactly one file. When any case of the suite's `F` has no holder, the mapper finds no map, and no case of that suite is outside the RED;
   - that file is not one of item 55's changed paths, and it is in the merge base's tree, as read below.

   A case that does not map, a case of a suite whose map fails, and a case in an added, changed or untracked file are never outside the RED.

   **The base tree.** The files the other conditions leave are read in one call, `git ls-tree -r -z --name-only <merge base> -- <paths>`. `<merge base>` is the commit item 55 computed. `<paths>` are those files' repository-relative paths (the suite's root prefix plus the mapped path), deduplicated and passed as they are. A file is in the base tree only when an output entry equals its path byte for byte; output is NUL-terminated, so no quoting applies. The call is not made when no file is left to read. If the read fails (an exit status other than 0, a signal, a failure to start git), `red` retains conservatively: no case is left out in this run, and the lock is today's. When `red` writes the lock, it prints one line on stdout, where point 4's line would go: `shipcraft: every failing case is locked: could not read the base tree (<error>)`. `<error>` is git's first stderr line, or the exit status or signal. The row then has `unchanged_dropped: null`, which no other row has, so the log can count these runs. This is a stdout line, not an item 59 warning, because it says what the lock holds.

   **Same file as a locked case.** The hook runs the test files that hold `failing_at_red` cases, and it blocks on every failure in those files, whether or not the case is locked (`Selection::blocks` in `suite.rs`, `judge_suite` in `contract.rs`, README fixed points 49 and 50). So a case outside the RED is left out only when no case that stays in `failing_at_red` maps to the same file. Otherwise it stays locked, as today, because the hook would refuse it anyway (`case-broke`) and the lock could never close. "Stays" is judged on `F` less the cases outside the RED, before item 53's second run. One pass is enough: a case kept by this rule lives in a file that already holds a locked case. This matters most with the redo exemption. HEAD's lock holds a case of an unchanged file, and another case of that file was skipped at RED (so it is not in `cases`) and fails now. That second case stays locked.
2. **The guard.** After the same-file rule, the cases outside the RED are left out only when at least one case of `F` is not outside the RED. When every case of `F` is outside the RED, nothing is left out, and `red` locks them as today. That covers a RED whose tests were committed before `red` ran, the item 66 known limit, and its battery fixtures.
3. **What is locked.** The cases left out are removed from `failing_at_red`, and also from `cases`. Item 46's `redo-drops-case` compares the lock's `cases` with later runs, and CI refuses `case-broke` for a case in `cases` that fails without being in `failing_at_red`, so a failing case cannot stay in `cases` alone. Then, on the cases that remain:
   - item 30.2's `suite-without-tests` is judged on them;
   - item 53's second run reruns only their suites and judges only them, so `red-not-reproduced` means every remaining case passed;
   - `files` is hashed as today, so the files of the cases left out stay protected: while the lock is open, the hook and CI refuse any change to them `test-changed` (`check_files`, rule 4), and deleting one `locked-file-deleted`. A case left out is not required to pass to close the lock, but its test cannot be edited to make it pass. No new lock field is needed: `files` already expresses "protected", and `cases`/`failing_at_red` "required".
4. **Reported.** When cases are left out, `red` prints one line on stdout, after item 53's `not locked, passed on a second run` line (when printed) and before `RED locked at` (`RED redone at` for `--redo`), only when it writes the lock:

   `shipcraft: not locked, failing in test files this RED did not change: <cases>; CI runs them`

   `<cases>` are byte-sorted, with item 52's list formatting and control-character escaping. The `red` row gets `unchanged_dropped`, the number of cases left out, only on rows that write a lock and only when that number is above 0. Rows without it read as 0. This keeps the exact row-key checks of items 59, 65, 66 and 75 unchanged wherever nothing is left out.
5. **Why this rule, and not a run at the base.** The first proposal reran, at the base, the suites that hold such cases, in a temporary `git worktree add --detach` checkout, and left out only the cases that failed there too, by the same case id. It was weighed and not taken:
   - **Cost.** It is a second full run of those suites, on top of item 53's.
   - **Dependencies.** A fresh worktree has no `node_modules`, virtualenv or build output. The suite runs there only after the project's install command, which Shipcraft does not know (item 75's note on parked item 77: how a tag's dependencies are prepared is undecided). Without it the base run errors, and the answer is "unknown".
   - **The unknown case.** A base run that cannot run or errors must not drop silently, so it would lock the case, exactly as today. In the projects that need this rule most (Node workspaces), that would be the common outcome.
   - **The same answer.** In the battery, the base run gives the same answer as this rule in every case but one (`v1-59.ci-longest`, where a test file rewritten with identical bytes fails only because of the RED's change).

   This rule reads only git, costs nothing, and its wrong answer is bounded. A case the RED broke through a file it changed (point 6) is left out instead of locked, so it costs a CI round trip, never an escape, like item 55's and item 65's limits.
6. **A RED whose stub breaks an existing test through a support file.** For example, the RED changes a product stub or a helper, and an unchanged test file now fails. That case is outside the RED, so this item leaves it out and lists it, and the GREEN is not bound to make it pass. This is the outcome the spec picks:
   - item 55 already gives it on a narrowed run, where that test does not run at all;
   - the line names it, so the RED session sees it and can stop;
   - CI runs every suite at HEAD and refuses `suite-red` once the lock closes with the case still failing.

   The line says "failing in test files this RED did not change", not "already failing", because Shipcraft has not run the base and cannot tell the two apart.
7. **Current behavior** on the paths this item touches (rule 14):
   - `red`'s base, changed paths, selection, fallbacks and their order, the selection line, item 66's comparison line and item 65's support line: keep.
   - The narrowed run's kept cases (only those of selected files): keep. Item 81 changes nothing there, except a redo's lock-file cases, which point 1 exempts.
   - The first run's refusals and their order (`[build]`, `check`, `no-report`, `error-before-assertions`, `group-failed`, `red-already-passes` on `F`, and for `--redo`, `redo-drops-case` before it): keep. `red-already-passes` is still judged on all of `F`.
   - `suite-without-tests`, item 53's second run and `red-not-reproduced`: keep, on the remaining cases (change: they no longer see the cases left out).
   - The lock: `format` 4, `files` hashed after the second run, `kind`, `reported_at`, `fixes_release`, the seal, `fs::write` of a new file, or for `--redo` the temporary file renamed over the old one. Keep. `cases` and `failing_at_red` lose the cases left out: change.
   - stdout: `RED locked at ...`, `RED redone at ...` with its three lists, the commit line, item 59's base warning and the GREEN guidance as the last line: keep. The new line: change.
   - The `red` row: `result`, `code`, `secs` (still the whole command), `selection`, `selected_files`, `fallback`, `rerun_dropped`, `redo`, item 75's fields: keep. `unchanged_dropped` is added as point 4 says.
   - The hook, CI, `close`, `status`, `report`, `pr` and `merge`: keep. CI still runs every suite at HEAD: a case left out that still fails makes `ci` refuse `suite-red` once no cycle is open, as it does today for any failure outside the lock.
   - Locks already written: keep.
   - `red --redo` when the new lock reads the same as HEAD's: it prints `shipcraft: RED unchanged: lock <path> already reads the same; nothing written.` and returns. It prints no `RED redone at` line, no three lists, no item 53 line and no GREEN guidance, and its row has no `rerun_dropped`: keep. Point 4's line is printed only when a lock is written, so it is not printed here, and that row has no `unchanged_dropped`. Cases left out still count in the comparison, so a redo that only leaves out cases HEAD's lock did not hold reads as unchanged.
   - The run-log row is best effort (`medicao::record`): it creates the common git directory's `shipcraft/` folder if missing, appends one line, and ignores any failure to create, open or write. One `red` row per command, whatever happens to it, and the exit code never depends on it: keep, also with `unchanged_dropped`.
   - Suite commands inherit `red`'s environment, `TMPDIR` included, and whatever they write in the working tree stays there. `red` creates each temporary JUnit report (`shipcraft-junit-<pid>-<nanos>.xml` under the temporary folder) and item 22's list files under `.git/shipcraft/tmp` (a folder it created is removed if empty), and removes them after each run: keep. The new base-tree read is one git call that writes nothing.
   - After a GREEN commit closes the lock, the post-commit hook (`close`) adds the closing commit `chore(shipcraft): close lock <id>` and writes its own run-log row. The battery's GREEN-commit cases see both the commit and the extra row: keep. A lock with fewer cases can close in an earlier commit, but how it closes does not change.
8. **Section changes.** Item 53's "a test already failing on the branch is still the RED's to fix" now holds only when it is in a file the RED changed, or when every failing case is outside the RED (point 2). Item 55's known limit "a failure already on the branch that lives in a selected file is still locked" stays as written.
9. **Touches.**
   - **Assertions that change, and nothing else:**
     - `v1-55.config` and `v1-55.removed` (Python and Node; `acceptance/lib/item55.sh`, `i55_verify`). `legacy55` is committed at `origin/HEAD` and unchanged, and it is left out next to the untracked failing `fresh55`. The check `any('legacy55' ...) == bool(reason)` becomes: `legacy55` is in neither key for these two modes, and it stays in both for `all`, `all-log-fails`, `support` and `committed`. `acceptance/pontos/55.md` changes with them.
     - `v1-65.monorepo-helper`, `v1-65.overlap-uncovered` and `v1-65.unmapped` (`acceptance/lib/item65.sh`): `legacy65` (api and jobs; suite b's in `overlap-uncovered`) is left out next to a failing case of an untracked or modified file. The expected `cases` and `failing_at_red` lose exactly those cases, and the row expects `unchanged_dropped` with their count. `acceptance/pontos/65.md` changes with them.
     - `v1-66.warnings` (`core66` and `landing66` left out; `jobs66` kept) and `v1-66.warnings-local` (`core66` left out) (`acceptance/lib/item66.sh`), with the same row field. Their warnings are unchanged. `acceptance/pontos/66.md` changes with them.
     - `v1-59.ci-longest` (`acceptance/lib/item59.sh`, `state()`): the api `test_anchor`, whose file is rewritten with the base's bytes and fails only because `api/value` changed, is left out (point 6's case). Its row key set gains `unchanged_dropped`. Its `ci` assertions (the missing `api:v2` cases) are unchanged, and so is `acceptance/pontos/59.md`'s line on it.

     No other assertion changes. The RED adjusts only the expected lock keys, the expected row keys and the new line in these cases.
   - **The version:** 2.35.0 in §11, `v1-62.version` and the other version cases item 69 lists.
   - **Must keep passing unchanged:**
     - **The redo exemption:** `v1-46.unchanged`, `v1-53.redo` (Python and Node; the flaky case is in HEAD's lock `cases`), `v1-60.lock-only`, `v1-60.growth`, `v1-65.redo-lock-only`, `v1-75.redo-unchanged`, `v1-75.legacy2-unchanged`, `v1-75.legacy3-unchanged`, and every other case of items 46 and 60.
     - **`--all`:** `v1-55.all`, `v1-55.all-log-fails`, `v1-60.all`, `v1-66.all`.
     - **No base, no merge base or git failed:** `v1-55.redo-base`, `v1-60.bad-base`, `v1-66.git-head`, `v1-66.git-candidate`, `v1-66.git-invalid`, `v1-66.git-status`, `v1-66.unrelated`, `v1-66.unrelated-first`, `v1-66.explicit-bad`, `v1-66.explicit-blob`, `v1-66.explicit-unrelated`, and, where item 80 has not landed, `v1-66.unborn`, `v1-66.unborn-remote`, `v1-14.1-primeiro-red-sem-commit`, `v1-17.primeiro-commit-verde-recusa`, `v1-17.primeiro-red-green-fecha`.
     - **The guard** (every failing case is outside the RED, so nothing is left out):
       - `v1-55.support`, `v1-55.committed`, `v1-50.reproduction`, `v1-60.no-owner`;
       - `v1-65.helper-only`, `v1-65.helpers-only`, `v1-65.unmapped-helper`, `v1-66.committed`, `v1-66.committed-local`;
       - item 16a's RED cases (`v1-16a.1-red-build` and the cases through `b16_prepare_green`), every `v1-17.*`, `v1-30.*` and `v1-32.*` case;
       - `v1-13.1-mesmo-nome-em-dois-arquivos`, `v1-13.1-mesmo-arquivo-em-duas-pastas`, the two jest `v1-13.1` cases, `v1-12.1-npx-tsc-com-traco`, `v1-9.1-monorepo-casos-por-suite`.
     - **A suite whose map fails** (an unmapped failing case): every `v1-22.*` case (`parcial`, `bytes-borda`, `bash` and `sem-mapa` included) and every `v1-51.*` case (`fallback` included). These are also item 53's wrapper cases (`v1-22.ambiente-red`, `v1-22.ambiente-build`, `v1-22.bash`, `v1-16a.1-red-build`).
     - **Narrowed runs**, which keep only changed files' cases: item 55's `main`, `no-base`, `support-test`, `base`, `ignored`, `redo`, `error`, `environment`, `log-fails`, `missing-base`, `repeated-all` and Go's `package`; items 59, 65 and 66's other cases; item 53's other cases.
     - The hook's judgment of every failure in a file it runs: `v1-13.1-caso-pulado-no-red-que-passa-a-falhar-bloqueia` and README fixed points 49 and 50.
     - The row-key checks of items 59, 65, 66 and 75 on every case where nothing is left out, `v1-38.*` and `v1-10.1-execucoes-jsonl` (extra keys are accepted), and every hook, CI, `close` and `status` case.
   - **New cases** include:
     - the field shape: an untracked new failing test beside a committed failing test of another suite, on a full run;
     - the same with the committed failing test in the same suite;
     - a RED whose stub breaks an unchanged test while its own test fails, with the line listing it;
     - every case of `F` outside the RED, where nothing is left out;
     - each condition of point 1 turned off on its own (`--all`, `no base`, an unmapped case, an added file, an untracked file, a redo case of HEAD's lock);
     - a case left out of `cases` and `failing_at_red`, with `files` still hashing its file;
     - a GREEN commit that edits the test file of a case left out is refused `test-changed`, and one that deletes it `locked-file-deleted`, also in `shipcraft ci`;
     - the second run not rerunning a suite whose only failing cases were left out;
     - the row field present only when cases are left out;
     - a failing `git ls-tree` at the merge base (a git shim): nothing left out, the stdout line, `unchanged_dropped: null`;
     - a path whose base-tree entry is a folder of the same name, or a longer path with the same prefix: not in the base tree;
     - the same-file rule: a pytest `red --redo` whose HEAD lock holds a failing case of an unchanged file, and another case of that file was skipped at RED and fails now. The second case stays in `failing_at_red`, and the redo commit is judged as today. A `red` whose untracked test fails, and an unchanged file holds a failing case beside a case of `F` that is not outside the RED (an unmapped one), keeps that case too.
10. **Measure and revert.**
   - **Metric:**
     - in POC-021's next after runs, locks that hold a case of a test file the RED did not change (1 in the 2.31.0 `after2-claude-existing` run);
     - over our own and adopters' next 10 REDs with `unchanged_dropped`, the cases left out that the RED had in fact broken, found when `ci` refuses `suite-red` on a case the line named and the base did not fail.
   - **Threshold:** 0 such locks in POC-021's runs; at most 1 case wrongly left out in those 10 REDs. Above that, the run at the base (point 5) is reconsidered as its own item.
   - **Revert:** `red --all` locks as today for one RED. A release drops the rule.
11. **Known limits.**
    - Shipcraft does not run the base, so a case the RED broke through a changed product or helper file is left out like one that already failed (point 6). CI catches it after the lock closes.
    - When the base equals `HEAD` (no remote, or working on the default branch), "unchanged since the base" means "already committed". A test committed before `red` alongside an uncommitted one is left out if it fails, although it may be the RED's own.
    - The guard keeps today's behavior when every failing case is outside the RED. A RED that changes only a helper, on a branch where an old test already fails, still locks that old failure.
    - A pre-existing failure that is left out still fails the project's CI (`suite-red`) after the lock closes. This item only keeps it out of the lock; making the base green is the project's work.
    - A case whose test file the RED rewrote with the same bytes is unchanged for git, and so outside the RED.
