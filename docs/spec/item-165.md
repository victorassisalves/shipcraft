# The suite command learns which step runs it (item 165)

Found by POC-058 (stage 3, 2026-12-22). An adopter's suite command narrows its run to the locked test files whenever `SHIPCRAFT_FILES` is set, so its hook stops building and running the whole workspace on every commit (8.4 h over 226 hooks). But section 6 gives the list variables to more than the hook: `red`'s narrowed first run (item 55) gets `SHIPCRAFT_FILES`, and `red`'s second run (item 53) runs as the hook does and gets both. So the same command also narrows `red`, and `red` stops checking the rest of the suite. A command cannot tell `red` from the hook today.

**A feature, not a fix: 2.100.0.** No released behavior broke its contract: the list variables reach exactly the runs section 6 names. A new variable given to the suite command is a minor version. Item 160 (PR 202) may also claim a version: the first to merge takes it, and the other moves to the next minor before its `red`.

Everything in item 22 (the list variables, their files, bytes and fallback), item 53 (the second run), item 55 (the narrowed first run and its fallback), item 57 (the hook's suite without the hook's git variables) and item 98 (the hook's controls) holds. Which suites run, with which command, filter, files, cases, folder and other environment, and every verdict, refusal, message, row and exit code, are today's. The only change is one more variable in the suite command's environment.

1. **The variable.** Each time `shipcraft` runs a suite's `command` (section 6, `[[suite]]` or the top-level form), the command's environment holds `SHIPCRAFT_STEP`, a literal value (never a path), one of:
   - `hook`: the run of `shipcraft check` (with or without `--commit-msg`), the commit hook's run, also when a person runs it by hand, on a copy of the index or in the tree;
   - `red-narrowed`: `red`'s narrowed first run (item 55), the command of each suite with a selected file;
   - `red`: every other suite run of `red`: its first run in full (`--all`, or no base to narrow from), the full run after a narrowed run falls back (item 55), and the second run (item 53);
   - `ci`: the suite run of `shipcraft ci`, also when `shipcraft pr` starts it.

   `red --redo` and `red --replace` run as `red` and get the same values. The value is the same for every suite of a run, whatever its `filter` (`shipcraft` or `command`), and does not depend on the list variables: a run whose `SHIPCRAFT_FILES` or `SHIPCRAFT_CASES` is not set (a list that is empty, a RED case that maps to no file, a list file that could not be written, item 22) still gets its step. It is set with `Command::env`, exactly those ASCII bytes, no newline.
2. **Nowhere else.** Every other process `shipcraft` starts gets no `SHIPCRAFT_STEP`: each suite's check (`check`/`verifica`, item 45), including the checks of `red`'s narrowed run; `[build]` and `init`'s `[build]` probe (items 16a and 131); git, `gh`, the review agent; and any hook git runs for a commit `shipcraft` makes. As with the list variables (item 22.2), a value inherited from the caller is removed when `shipcraft` starts, so a command that gets no step from `shipcraft` gets none at all, and a suite command gets only the value point 1 names, never the inherited one.
3. **The command decides.** `shipcraft` never reads the variable back, and a command that ignores it runs exactly as today. A later minor version may add a value; a command that meets a value it does not know chooses what to do.
4. **Docs.** Section 6's "Any runner: the RED cases as files" gains, after the paragraph that starts `A variable is set only when its list is not empty.`, this paragraph:

   ``Every suite command `shipcraft` runs also gets `SHIPCRAFT_STEP`, a literal value naming the step that runs it: `hook` (`shipcraft check`, the hook's run), `red-narrowed` (`red`'s narrowed first run, item 55), `red` (every other suite run of `red`, item 53's second run included) or `ci` (`shipcraft ci`), whether or not a list variable is set. No other command `shipcraft` runs gets it, even when inherited. A command can narrow the hook alone with it (item 165).``

   Section 6 links this item after that paragraph: `- [The suite command learns which step runs it (item 165)](spec/item-165.md)`. Section 11's sentence reads 2.100.0.

**Known limits.**
- A binary before 2.100.0 sets no `SHIPCRAFT_STEP`; a project whose command needs it raises `shipcraft_min` to `2.100`. With no step, a command cannot tell a run apart and should run as it does today.
- `review`'s reviewer runs whatever commands it chooses, with every `SHIPCRAFT_*` variable removed (item 63); those runs get no step.

**Current behavior** on the paths this item touches, each marked keep or change:
- `main` removes `SHIPCRAFT_CASES` and `SHIPCRAFT_FILES` at start (item 22.2): keep; change: it also removes `SHIPCRAFT_STEP`.
- The hook (`check`): its suites only those with a locked case, the command filtered or as written, the list variables, the copy or the tree, without the hook's git variables (item 57), its verdicts, refusals, `hook.log` (item 139) and run-log row: keep; change: the suite command also gets `SHIPCRAFT_STEP=hook`.
- `red` and `red --redo`/`--replace`: the build in the tree, the narrowed first run with each suite's check and `SHIPCRAFT_FILES` only, the fallback full run without checks, the full first run with checks, the second run as the hook runs, its lock, `red.log`, run-log row, `next:` line and refusals: keep; change: each suite command also gets the step of point 1.
- `ci`: the build, the copy when the tree is dirty, the checks, the full run without list variables, its verdicts and row: keep; change: the suite command also gets `SHIPCRAFT_STEP=ci`. `pr`'s local CI child (`shipcraft ci --base <tip> --pr`): keep; it gets `ci` through that child.
- Checks, `[build]`, `init`'s probe, the review agent (which already drops every `SHIPCRAFT_*`, item 63), git and `gh`: keep, and none gets the step.
- Standing effects (run-log rows on every `hook`, `red`, `ci`, `pr`, `review` and `merge`; `red` writing `.shipcraft/locks/<id>.json`; `init` writing `.shipcraft/locks/.gitkeep`; the post-commit closing commit; suites, checks and `[build]` with the caller's `TMPDIR`, on a copy or in the tree as section 2 says): keep. A case takes its baselines after its setup commits.

**Touches.** Read first:
- **The version:** 2.100.0 in section 11 and `nucleo/Cargo.toml`: the cases that read section 11 or the manifest (`v1-62.version`, `v1-64.version`, `v1-67.version`, `v1-69.version`, `v1-87.version`, `v1-103.version`, `v1-108.version` and the others that do).
- **Must keep passing unchanged:** item 22's cases (`v1-22.ambiente-red`, `ambiente-ci`, `ambiente-verifica`, `ambiente-build`, `ambiente-vazio`, the `bytes-*`, `listas-dedup`, `sem-mapa`, `parcial`, `temporario-falha` and `filtro-*` cases), which pin the list variables and their absence; item 53's (`v1-53.environment` and the rest) and item 55's (`v1-55.environment` and the rest); item 63's `env-*` cases (the reviewer's environment drops `SHIPCRAFT_*`); the other cases that read the list variables in their suite command (items 65, 71, 79, 81, 98, 132, 136, 139, 140, 149, 152, 155); items 116 to 119's structural cases (every file they cap stays at most 600 lines).

**New cases** go in `acceptance/lib/item165.sh`, profile `core`, ids `v1-165.<name>`, with real git fixture repositories (`--lang other`, no network). Each fixture's suite command writes what it got (`${SHIPCRAFT_STEP-unset}`, and whether each list variable is set) to a file outside the repository, one line per run, and its check and `[build]` do the same to their own files. A case never reads the battery's own environment: this repository's hook runs the battery with a step of its own, so every case runs its `shipcraft` with `SHIPCRAFT_STEP` set to a stale value (`stale`) by the case, and asserts on what the fixture's commands wrote. Estimate, about 16:
- point 1, `hook`: a commit with an open lock, `filter = "shipcraft"` and `filter = "command"` (2); a RED case that maps to no file, so `SHIPCRAFT_FILES` is not set and the step still is (1); two suites, each gets `hook` (1); the hook on a copy of the index (a partly staged change) (1);
- point 1, `red`: the narrowed first run gets `red-narrowed` and its second run `red` (1); `red --all` gets `red` on its first and second runs (1); a narrowed run that falls back (item 55) gets `red-narrowed` then `red` on the full run (1); `red --redo` gets the same values as `red` (1);
- point 1, `ci`: `shipcraft ci --base <ref>` gets `ci`, on a clean tree and on a dirty tree (a copy) (2);
- point 2: with the stale value inherited, each suite's check gets none (`unset`) in the hook-free runs that call it (`red`, `ci`) (1); `[build]` gets none in `red` and `ci` (1); a suite command never gets `stale` (asserted in every case above);
- point 3, control: a command that ignores the variable gives today's verdicts: a `red` that locks and a hook that closes the lock (1);
- point 4: section 6's paragraph and link, and section 11's 2.100.0 (static) (1).
