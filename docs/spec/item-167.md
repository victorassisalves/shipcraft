# `init` tries the package suites a nameless root vitest config governs, and runs them from the root when only that works (item 167)

Found by POC-051's rerun on 2.101.0 (2026-12-27, six simulated adopters). excalidraw at `d732d4f` is a yarn workspace with one root `vitest.config.mts`, no vitest projects and `setupFiles: ["./setupTests.ts"]`. `init` wrote six package suites and said `ready`. From a package folder `./setupTests.ts` names no file, so all 152 test files failed to load; from the root the same runner passes 152 files. The hook accepted the setup commit, and the first `shipcraft ci` refused `suite-red`, "fix the code, or open the new test cycle", which leads nowhere. The adopter got out by writing the suite by hand.

**A feature, not a fix: 2.102.0.** Item 71 says a kept suite "may still not run correctly inside its package" and that `init` "does not prove it". `red` runs without `--fix`.

**What the runner does** (measured 2026-12-27 on vitest 2.1.9, 3.0.6, 4.1.12 and 5.1.2, on a two-package workspace with excalidraw's shape):
- `vitest list --filesOnly --json` at the root lists every file and gives none a `projectName`. It never loads a file, so it does not see the defect.
- One test file run inside its package: 2.1.9 to 4 find the root config by walking up and fail to load `./setupTests.ts`; 5 does not look above the folder, so the file loads without the setup and its test fails. From the root it passes on all four.
- A file that does not load, or holds no test, is still in the JUnit: one failed `<testcase>` whose `classname` and `name` are the same text, the file's path. A real test carries its own name there.
- `vitest run ./<dir>/` from the root runs the files whose path contains `<dir>/`, wherever it appears in the path. excalidraw's six suites in that form give `shipcraft ci` ok, 2747 cases, the whole suite.
- On excalidraw one file per package took 5.5 s for the six packages and 12.6 s from the root; the whole suite takes 28 to 46 s.

Everything in item 71 holds: when its probe runs, how it reads the answer, which suites convert to `--project`, and every line it prints. The points below add a step after it, for suites it kept.

1. **Which suites are tried, and how.**
   - **When.** Item 71's probe ran and answered with a list of at least one entry, and **every** entry of the whole answer has the empty name (as item 71 reads names: absent, not a string, or `""`). That is a root config that defines no named project. With one named entry anywhere, or no usable answer, nothing in this item runs and `init` is today's.
   - **Which.** Each vitest suite of the plan whose folder is not `.` and to which at least one entry belongs, in suite order. Other suites (jest, or none of its files listed) keep today's form and line.
   - **The sample.** The suite's first three listed files (all of them when fewer), in byte order of their paths as the answer gives them.
   - **A try** is the vitest command `init` writes today for the suite (`npx --no -- vitest run --reporter=default --reporter=junit --outputFile.junit={junit}`), `{junit}` replaced by a new file in the temporary folder that is removed afterwards, followed by the sample's paths, each shell-quoted, run by `sh -c` in the folder being tried, in its own process group, with an empty stdin, its output discarded, and the environment item 71's probe gets (no `SHIPCRAFT_CASES`, `SHIPCRAFT_FILES` or `SHIPCRAFT_STEP`).
   - **What a try says**, from the JUnit read as `shipcraft` reads any report, never from the exit code:
     - *green*: at least one case, and none failed or in error (skipped cases count as cases);
     - *red*: not green, and at least one case whose `name` differs from its `classname` (a test was reached);
     - *no test*: every case has `name` equal to `classname`, or the report has no case, or the command ended by itself and left no readable report;
     - *unknown*: the command could not start, was stopped by a signal, or was stopped by the limit.
   - **The limit.** One limit of 60 s covers all tries of one `init` together, counted from the first. At the limit the running try's process group is killed, and it and every later try are *unknown* without running.
2. **What `init` does with it.** Each suite is first tried inside its folder:

   | Inside the package | From the root | The suite |
   |---|---|---|
   | green | not tried | keeps today's form |
   | unknown | not tried | keeps today's form, *not tried* line |
   | red | green | converts |
   | red | anything else | keeps today's form (its own tests fail) |
   | no test | green or red | converts |
   | no test | no test or unknown | keeps today's form, *runs no test* |

   - **A suite that may not convert is not tried from the root**, and its root column reads *no test*, when its folder path holds a character item 71's point 3 refuses in a glob, or when the canonical path of an entry that does not belong to it contains `<dir>/`, ignoring ASCII case (`packages/api/` also matches `old/packages/api/x.test.ts`, and the suite would run another folder's tests).
   - **The converted form** is item 71's root form (its point 4: root `.`, prefixed globs, the check that enters the package, the suite's name and place, the `[[suite]]` form always), with the folder where the project was: `command = "npx --no -- vitest run ./<dir>/ --reporter=default --reporter=junit --outputFile.junit={junit}"`, `./<dir>/` shell-quoted when it holds a character other than `A-Z a-z 0-9 / . _ -`.
   - **The lines.** Item 71's one line per candidate stays where it is, in suite order. A converted suite's line is, instead of item 71's:
     `shipcraft: suite <name> runs from the repository root on ./<dir>/: the test files init tried do not run inside the package, and run from the root`
     A suite that keeps its form keeps item 71's line. After it comes, for a *not tried* suite, `shipcraft: suite <name> was not tried: <how>`, `<how>` one of `could not start`, `was stopped by signal <n>`, `the 60 s limit passed`; and for a *runs no test* suite, `shipcraft: suite <name> runs no test: run \`npx --no -- vitest run\` in <dir> to see why`. `<name>` and `<dir>` are escaped as in item 52's lists.
   - A green suite and a red one print nothing new.
3. **`ready` only when every suite tried runs a test.** With at least one *runs no test* suite, the line `shipcraft: ready. Commit <list>;` and the line after it are replaced, in the same place, by:

   ```
   shipcraft: not ready: <n> suite(s) run no test: <names>. In .shipcraft.toml, set the root and command that run them, or fix what vitest reports;
   shipcraft: then commit <list>, write the failing test and stub, and run `<inv> red`.
   ```

   `<list>` is today's list, unchanged (`.shipcraft.toml, ... and .shipcraft/locks/`); `<names>` the suites' names in suite order, as item 52's lists print them; `<inv>` item 131's invocation. Everything else is written and printed as today, and the exit code stays 0: the files are there to be corrected, and a second `init` keeps the config.
   **Docs.** `docs/spec.md` section 3 links this item right after item 71's link, and section 11's sentence reads 2.102.0.

**Measure and revert.**
- **Metric:** on excalidraw at `d732d4f`, a fresh `init` with no hand edit is followed by `shipcraft ci` ok; over the next 5 adopter inits, 0 suites that run no test after `ready` in this layout, and at most 20 s added to `init`.
- **Revert:** a release drops the tries; projects keep the config they have.

**Known limits.**
- Only this layout is tried. A single-package project, a workspace whose root config names projects, jest, Python and Go keep today's `ready`, which proves nothing about their suites. The POC's other five adopters had no such defect; trying every runner costs side effects this item does not take on (`uv run` creating an environment, a suite of minutes).
- `init` now runs up to three of the project's test files per suite. What they write stays in the tree, as with `[build]`'s and item 71's probe, and is not named.
- Three files stand for the suite: a config that breaks only other files is not seen.
- A suite whose sample fails in both places, reaching a test, is left to `red` and `ci`.
- On vitest 2.1 an `--exclude` with an absolute path does not remove a file that the folder argument selects, so the hook of a converted suite may run the package's other files too: slower, with the verdict of today's fallback.
- A test file added later under another folder whose path contains `<dir>/` also runs in the suite.
- The six vitest starts cost more than one: excalidraw's `ci` took 68 s with the five type checks, 31 s with one hand-written suite and no check. A project may join them by hand.

**Current behavior** on the paths this item touches, each marked keep or change:
- `init`'s order: plan, install, hook decision, `raise_min`, `[build]` inference and its run, item 56 and 72's checks, item 71's probe, the language or workspace line, item 71's lines, the writes with their rollback, the `AGENTS.md` block, briefs, the `[build]`, check, local, hook-manager, `--github` and review lines, item 131's and 134's warnings, the closing lines and the CI line. Keep; new: the tries run right after item 71's probe, before anything is printed or written, and point 2's lines sit among item 71's.
- Item 71's probe: one `npx --no -- vitest list --filesOnly --json` from the root, 60 s of its own, its failure line, its conversions, and nothing it writes removed: keep. With an answer that has a named entry, or is empty, or is unusable, `npx` is called exactly once, as today.
- The suite form and line of a nameless suite, `runs inside its package: its vitest project name is not one shipcraft writes in a command`: keep unless it converts.
- `ready` and the line after it: keep, except in point 3.
- The config text for suites that do not convert, `write_once`, `.shipcraft/locks/.gitkeep`, hooks and hook managers, `CLAUDE.md`'s import, `shipcraft_min`, exit codes (0; 1 for a refusal with nothing written; 2 with the rollback when a write fails), no run-log row, a kept `.shipcraft.toml` (no probe, no try, `ready` as today), `--lang other` and `--lang node` (one suite at `.`): keep.
- Downstream, for a converted suite: `red`, the hook and `ci` run its command and check from `.`; its case ids are `<name>:<path from the root>::<test>`; item 154 locks the root config and its setup files as for any root suite. For every other suite: keep.
- Standing effects a case may meet while it builds a fixture or goes on to `red` and `ci`: a row in `.git/shipcraft/runs.jsonl` for every hook, `red`, `ci` and `close` run; the lock `red` writes; the closing commit of the post-commit hook; suites run with the caller's `TMPDIR`: keep. `init` appends no row.

**Touches.** Read first:
- **The version:** 2.102.0 in section 11 and `nucleo/Cargo.toml`: the cases that read them (`v1-62.version`, `v1-87.version`, `v1-164.docs`, `v1-165.docs`, `v1-166`'s docs case and the others) read the manifest, so none changes.
- **Must keep passing unchanged:** every `v1-71.*` case. Their fake `npx` asserts one call; in each, the answer has a named entry (`v1-71.unnamed`, `null-name`, `number-name`, `unsafe-empty` leave `web` named), is empty of the suite's files with `web` named, or is unusable, or no probe runs, so nothing is tried. Item 51's (`v1-51.*`, a config written before `init`), item 9's (`v1-9.1-*`), item 56's and 72's workspace cases, item 131's, 134's, 147's, 150's and 153's `init` cases (no root vitest config with a workspace, so no probe), item 154's (`v1-154.*`), item 68's closing lines, and items 116 to 119's structural cases (every file they cap stays at most 600 lines).

**New cases** go in `acceptance/lib/item167.sh`, ids `v1-167.<name>`, profile `node`. A fake `npx` on `PATH`, as item 71's, answers `vitest list` and `vitest run` (canned JUnit by folder and files) and records its arguments, folder and environment; the `real-*` cases use the vitest 2.1.9 the battery's cache already holds. No network. Estimate, about 30:
- **reproduction first**, `real-repro`: excalidraw's shape with real vitest (two packages, root config with `setupFiles: ["./setupTests.ts"]` that sets a global the tests read). `init`, commit, `shipcraft ci --base <base>`: on main today `ci` refuses `suite-red`; after the change both suites have root `.` and the folder command, and `ci` is ok (1);
- `real-red`: on that converted workspace, a new failing test in one package is locked by `red` under that suite's name, and its GREEN commit closes the lock (1); `real-own-config`: a package with its own `vitest.config.ts` that works inside it stays (1);
- point 1: which calls run and with what (arguments, folder, order, sample of three in byte order out of five, one and two files; a path with a space and a quote; environment without the three variables, stdin empty) (4); one named entry: one call only (control) (1); a jest sibling and a vitest suite with no listed file are not tried (1); the JUnit file is gone afterwards (1);
- point 2, one case per row of the table, with *no test* reached four ways (load failure, a file with no test, an empty report, no report) and *unknown* by a signal and by the limit (one case: the first try hangs with a child holding the pipe, the group is killed, the second suite is not tried, `ready` is printed) (11); a red case beside a load failure in the sample is *red*; a skipped-only sample is green (2); the folder-character guard and the `old/packages/api` guard, in another case (2); a folder with a space quoted in the command, the check and the globs (1); a mixed workspace: one suite converts, one stays, in suite order (1);
- point 3: the two lines with one and with two suites, the `npx -- shipcraft` form of `<inv>`, exit 0, files written (2); a second `init` keeps the config, tries nothing and says `ready` (control) (1);
- docs: section 3's link after item 71's and section 11's 2.102.0 (static) (1).
