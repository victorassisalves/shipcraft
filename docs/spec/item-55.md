# `red` runs the changed test files (item 55)

Before item 55, `red` ran every suite in full to learn which cases fail, and most of that run went to tests the RED never touched. On Shipcraft's own repository a `red` took 1,521 s at 2 jobs (`metrics/dogfood-hook-2026-10-27.md`), while a whole item takes about 10 min from RED to main (median). On an adopter project (15,774 cases) a `red` took about 6 min. A full run also locks a failure the RED did not cause: a test that already fails on the branch, in a file the RED never touched, became part of the contract (the same adopter project). POC-020 replayed items 41 to 50 with only the RED's changed test files run: it missed 0 of 212 failing cases and ran a median of 1.7% of the cases.

**The base.**
- `red` takes `--base <ref>` when given, else `refs/remotes/origin/HEAD`, and resolves it with `git rev-parse --verify <ref>^{commit}`.
- The base commit is the merge base of `HEAD` and that commit, as `git merge-base --all` gives it, and there must be exactly one.
- Anything else falls back to the full run: no ref, a ref that is not a commit, an unborn `HEAD`, zero or several merge bases, or a git command that fails.

**The changed paths.**
- They are the union of two lists:
  - the paths that `git diff -z --name-status --no-renames <base commit>` reports between the base commit and the working tree (tracked files, staged or not, compared by their final content, mode and type; a path whose changes cancel out is not changed);
  - untracked, non-ignored files, from `git ls-files -z --others --exclude-standard`.
- Ignore rules apply only to untracked files: a tracked file under an ignored folder that changed is a changed path.
- If either command fails, `red` falls back to the full run.

**The selection.**
- A suite's *selected files* are its changed paths that:
  - match the suite's globs, read and matched exactly as protection reads them;
  - and are not `.shipcraft.toml` itself.
- Paths are relative to each suite's `root`.
- Each selected file must be a readable regular file as `lstat` sees it (a symlink is not one), and every path git reports must be valid UTF-8. Otherwise `red` falls back to the full run (`unreadable path`).
- A changed path that matched a suite's globs at the base commit and was deleted or is no longer a regular file makes `red` fall back to the full run. So does a changed `.shipcraft.toml`, except an added one when item 129 finds that the merge base holds neither `.shipcraft.toml` nor `.sc2.toml` (the install narrows); a failed read of the legacy file keeps the full run.

**The narrowed run.** When some suite has selected files and no fallback applies:
1. `red` runs `[build]` as today.
2. It runs the suites in configuration order, each with today's steps in today's order. A suite with selected files runs its `check`, then its command. A suite with none runs its `check` and skips its command. A failing `check` refuses as today, at once; coverage is judged only after every suite has run.
3. The command of a suite with selected files runs with the hook's filter for its RED files (`filter = "shipcraft"`), where the selected files stand in for the RED files:
   - for pytest, vitest and jest, every other present test file of the suite is left out, and vitest also gets each selected file as a positional argument;
   - for Go, every `./...` of the command becomes the packages of the selected files, as in the hook, with no `-run`: the whole package runs, and its cases from other files are left out below;
   - with `filter = "command"`, the command runs as written;
   - for any runner, `SHIPCRAFT_FILES` lists the selected files (absolute, NUL-terminated, deduplicated, in byte order, as in section 6), and `SHIPCRAFT_CASES` is not set.

**Coverage, judged before any verdict on the narrowed run.**
- `red` maps each case of each report to its file with the hook's mapper (section 6: the map from case ids to locked files, with the hook's rules for roots and leading parts).
- It falls back to the full run, without judging the narrowed reports, when:
  - a suite that ran gives no readable report;
  - the mapper finds no single map for a report;
  - a case of a report maps to no file, or to more than one;
  - or a selected file holds no case of any outcome. This last one is a helper, fixture or runner config that tests depend on, or a file the runner did not run, and `red` cannot know which tests depend on it.
- Otherwise the narrowed run stands. Its reports keep only the cases that map to a selected file. Cases from other files that the runner ran anyway are left out, so they are neither in `cases` nor in `failing_at_red`. The result is then judged with today's refusals and precedence (`error-before-assertions`, `group-failed`, `red-already-passes`, `suite-without-tests` on the suites that ran).

**The full run.**
- On a fallback, `red` runs today's `red`: every suite, every step.
- If the fallback was decided after the narrowed run had started, `[build]` and the checks already run are not repeated. The suites run again in configuration order: a suite whose check has not run yet runs it first (a failing one refuses as today), then every suite's command runs once in full, without the narrowed lists. The narrowed reports are discarded.
- Only the full reports supply `cases`, `failing_at_red` and item 53's `F`.

**What the lock holds.**
- `files` is computed exactly as today: every locked file of every suite, hashed. Protection does not narrow.
- `cases` holds the kept cases of the reports that stand. After a narrowed run, that means the selected files' cases only, so `--redo`'s `redo-drops-case` compares only those.
- `failing_at_red` comes from those cases as today, then item 53's second run, unchanged.

**Reported.**
- `red` prints one line before its usual lines, on success and on any refusal after the selection is decided:
  - after a narrowed run: `shipcraft: red ran the changed test files: <n> of <m>`;
  - after a fallback: `shipcraft: red ran every suite: <reason>`.
- `<n>` is the number of distinct selected files, by repository path. `<m>` is the number of distinct locked files across the suites, by repository path.
- `<reason>` is the first that applies, in this order: `--all`, `no base`, `no merge base`, `git failed`, `config changed`, `protected file removed`, `unreadable path`, `nothing selected`, `no report`, `case without file`, `file without cases`.
- The `red` row of the run log gets three fields when the selection is decided:
  - `selection`: `"changed"` or `"all"`;
  - `selected_files`: `<n>` when a narrowed run started (kept after a later fallback), else 0;
  - `fallback`: the reason, or `null` after a narrowed run.
- A `red` refused before the selection is decided (`lock-open`, a config error) writes its row without the three fields. Each `red` command still writes one row.

**Options.**
- `--all` forces the full run.
- `--base <ref>` names the base.
- `--redo` narrows too, with the lock's files added to the selection (item 60). `--base` and `--all` apply to it as to `red`.
- A repeated option or a `--base` without a value is invalid arguments (exit `2`).

**Section 6.** The exception that lets `red` pass `SHIPCRAFT_FILES` now covers two runs, under the same rules:
- the first run when it is narrowed, which gets `SHIPCRAFT_FILES` only;
- the second run of item 53.

**Unchanged.** The hook, CI (which runs every suite at HEAD and refuses `suite-red`), the lock format, `check`, `close` and item 53's second run.

**Battery.**
- The cases whose projects have an `origin` with `origin/HEAD` (`remote_setup`, `pr_main`) now narrow when their RED changes test files. Their assertions must hold unchanged:
  - `v1-40.trava-aberta`;
  - `v1-42.closed-*`;
  - `v1-50.reproduction`, whose tests sit in the base already, so it falls back with `nothing selected`;
  - `v1-38.*`, one `red` row per command;
  - `v1-44.local-red`, `v1-44.github-red`, `v1-44.off-red`;
  - `v1-10.1-execucoes-jsonl`.
- The cases with no `origin` run in full as before (since item 66: because their tests are committed at the base it finds, so nothing is selected), and their command and environment counts stay as they are: `v1-22.ambiente-red`, `v1-22.ambiente-build`, `v1-22.bash`, `v1-53.*`, `v1-16a.1-red-build`, `v1-45.red-order`.

**Versions.** The item raises the binary to 2.13.0. No lock or config field changes.

**Known limits.**
- A case outside the selected files that the RED breaks is not run at RED, for example through a product stub the RED changed, or through a helper outside the globs. CI refuses it later as `suite-red`. This costs time, never an escape.
- A selected file holding cases proves only that it ran, not that no other test depends on it. A vitest test file that other test files import, or a pytest file that registers fixtures for others, can change their results unseen until CI.
- A failure already on the branch that lives in a selected file is still locked.
- `origin/HEAD` is taken as the remote's default branch as this clone last recorded it. If the default branch changed since, `red` narrows against the old one and may select more files or fewer: a failing test that is only on the old branch is then missed at RED, and CI catches it. `--base` overrides it.
- Go's case-to-file map reads test declarations line by line, as the hook does. A test it does not recognize maps to no file, so it falls back to the full run.
- A fallback after a narrowed run costs both runs. The log's `fallback` field measures how often that happens.
