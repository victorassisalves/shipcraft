# `init` tries the package suites a nameless root vitest config governs, and runs them from the root when only that works (item 167)

Found by POC-051's rerun on 2.101.0 (2026-12-27, six simulated adopters). excalidraw at `d732d4f` is a yarn workspace with one root `vitest.config.mts`, no vitest projects and `setupFiles: ["./setupTests.ts"]`. `init` wrote six package suites and said `ready`. From a package folder `./setupTests.ts` names no file, so all 152 test files failed to load; from the root the same runner passes 152 files. The hook accepted the setup commit, and the first `shipcraft ci` refused `suite-red`, "fix the code, or open the new test cycle", which leads nowhere. The adopter got out by writing the suite by hand.

**A feature, not a fix: 2.102.0.** Item 71 says a kept suite "may still not run correctly inside its package" and that `init` "does not prove it". `red` runs without `--fix`.

**What the runner does** (measured 2026-12-27 on vitest 2.1.9, 3.0.6, 4.1.12 and 5.1.2, on a two-package workspace with excalidraw's shape):
- `vitest list --filesOnly --json` at the root lists every file and gives none a `projectName`. It never loads a file, so it does not see the defect.
- One test file run inside its package: 2.1.9 to 4 find the root config by walking up and fail to load `./setupTests.ts`; 5 does not look above the folder, so the file loads without the setup and its test fails. From the root it passes on all four.
- A file that does not load, or holds no test, is still in the JUnit: one failed `<testcase>` whose `classname` and `name` are the same text, the file's path. A real test carries its own name there.
- `vitest run ./<dir>/` from the root runs the files whose path from the root contains `<dir>/`, wherever it appears. excalidraw's six suites in that form give `shipcraft ci` ok, 2747 cases, the whole suite.
- On excalidraw, on a busy machine, the folder list and a three-file run from the root took 33 s for the six suites together, all green; the whole suite takes 28 to 46 s there, but runs to minutes in other projects.
- vitest matches the folder argument against the path from its root, so the folders above the checkout do not count.

Everything in item 71 holds: when its probe runs, how it reads the answer, which suites convert to `--project`, and every line it prints. The points below add a step after it, for suites it kept. A package suite the root config governs now runs from the root even when it also passes inside its package today: the root is where that config was written to run.

1. **Which suites are tried, and how.**
   - **When.** Item 71's probe ran and answered with a list of at least one entry, and **every** entry of the whole answer has the empty name (as item 71 reads names: absent, not a string, or `""`). With one named entry anywhere, or no usable answer, nothing in this item runs and `init` is today's.
   - **Which.** Each vitest suite of the plan, in suite order, whose folder `<dir>` is not `.`, to which at least one entry belongs, and whose folder holds no vitest config of its own: no regular file, not followed, with one of item 71's names (`vitest.workspace`, `vitest.projects`, `vitest.config`, `vite.config`, in its seven extensions) directly in it. So the root config is the one that governs it. Every other suite keeps today's form and line and is not tried.
   - **The announcement.** With at least one such suite, before the first command, on stdout: `shipcraft: trying up to 3 test files of each of <n> suite(s) before saying ready; this can take a minute`.
   - **The sample.** The suite's first three entries (all of them when fewer), in byte order of their `file` text as the answer gives it; the commands get that text. Belonging uses item 71's canonical paths.
   - **A try** in a folder is the vitest command `init` writes today for the suite (`npx --no -- vitest run --reporter=default --reporter=junit --outputFile.junit={junit}`), `{junit}` replaced by a new path in the temporary folder, followed by the sample's paths, each shell-quoted, run by `sh -c` in that folder.
   - **The folder list** is `npx --no -- vitest list ./<dir>/ --filesOnly --json` run at the root, `./<dir>/` as one argument, read as item 71 reads its probe's answer.
   - **How both run.** In their own process group, with an empty stdin and the environment item 71's probe gets (no `SHIPCRAFT_CASES`, `SHIPCRAFT_FILES` or `SHIPCRAFT_STEP`) plus `CI=1`, so vitest writes no missing snapshot and never watches. A try's output is discarded. A command ends when the process `shipcraft` started ends, whatever its descendants do; what is left of its group is then killed. Each has 60 s; at the limit its group is killed, and no later command of this item starts.
   - **What a try says**, the first that holds:
     - *unknown*: it could not be started, was stopped by a signal, or passed the limit (whatever its report holds), or did not start because an earlier command passed the limit;
     - *green*: its JUnit, read as `shipcraft` reads any report, has at least one case and none failed or in error (skipped cases count as cases);
     - *red*: at least one case that is not skipped and is a test. A case is **not** a test when its `name` is the path of a sample file relative to the folder of the try (how vitest reports a file that did not load or holds no test), or its `classname` is `vitest unhandled errors`;
     - *no test*: anything else, a missing or unreadable report included.
     The exit code is not read. The report file is removed after it is read; failing to remove it changes nothing.
2. **What `init` does with it.** For each suite, before the next one: its root step, then, when the table asks, a try inside its folder.

   **The root step** is one of:
   - **barred**, with no command run, when `<dir>` holds a character item 71's point 3 refuses in a glob, or contains `pytest`, `gotestsum`, `go test` or `jest` (`shipcraft` recognizes a suite's runner by those words in its command, which would now hold the folder);
   - **barred**, after the folder list, when the list's canonical files are not exactly the canonical files of the entries that belong to the suite (vitest reads the folder argument as part of a path, so `./packages/api/` may also select `old/packages/api`; under a root `test.dir` it may select more);
   - *unknown*, when the folder list gives no usable answer or did not run;
   - otherwise what a try at the root says.

   | Root step | Inside the package | The suite |
   |---|---|---|
   | green | not tried | converts |
   | red | green | keeps today's form |
   | red | red, no test or unknown | converts |
   | no test or barred | green or red | keeps today's form |
   | no test or barred | no test | keeps today's form, *runs no test* |
   | no test or barred | unknown | keeps today's form, *not tried* |
   | unknown | not tried | keeps today's form, *not tried* |

   The root comes first because the root config governs the suite: inside the package vitest 2 to 4 read that config against the wrong folder, and vitest 5 does not read it at all.
   - **The converted form** is item 71's root form (its point 4: root `.`, prefixed globs, the check that enters the package, the suite's name and place, the `[[suite]]` form always), with the folder where the project was: `command = "npx --no -- vitest run ./<dir>/ --reporter=default --reporter=junit --outputFile.junit={junit}"`, `./<dir>/` shell-quoted when it holds a character other than `A-Z a-z 0-9 / . _ -`.
   - **The lines.** Item 71's one line per candidate stays where it is, in suite order. A converted suite's line is, instead of item 71's:
     `shipcraft: suite <name> runs from the repository root on ./<dir>/, so the root vitest config applies`
     A suite that keeps its form keeps item 71's line. Right after it comes, for a *not tried* suite, `shipcraft: suite <name> was not tried: <how>`, `<how>` one of `could not start`, `was stopped by signal <n>`, `a command passed its 60 s` (also for every suite after it), or, for the folder list's other failures, `\`vitest list\` <how>` with item 71's words (`exited <code>`, `printed no file list`, `could not be read`); and for a *runs no test* suite, `shipcraft: suite <name> runs no test: run \`npx --no -- vitest run\` in <dir> to see why`. `<name>` and `<dir>` are escaped as in item 52's lists.
     A suite kept because its inside try is green or red gets no new line.
3. **`ready` only when every suite tried runs a test.** With at least one *runs no test* suite, the line `shipcraft: ready. Commit <list>;` and the line after it are replaced, in the same place, by:

   ```
   shipcraft: not ready: <n> suite(s) run no test: <names>. In .shipcraft.toml, set the root and command that run them, or fix what vitest reports;
   shipcraft: then commit <list>, write the failing test and stub, and run `<inv> red`.
   ```

   `<list>` is today's list, unchanged (`.shipcraft.toml, ... and .shipcraft/locks/`); `<names>` the suites' names in suite order, joined by `, ` and each escaped as above, all of them; `<inv>` item 131's invocation. Everything else is written and printed as today, and the exit code stays 0: the files are there to be corrected, and a second `init` keeps the config, tries nothing and says `ready`. A *not tried* suite does not stop `ready`: its line says what was not proved.
   **Docs.** `docs/spec.md` section 3 links this item right after item 71's link, and section 11's sentence reads 2.102.0. `README.md`'s sentence on `init`'s last lines (`shipcraft: ready. Commit …`) gains: `, or, when a suite it tried runs no test, with \`shipcraft: not ready\` and the suites to fix`. The refusal in `install.rs` that names the `ready` line stays as it is (item 80's cases read it).

**Measure and revert.**
- **Metric:** on excalidraw at `d732d4f`, a fresh `init` with no hand edit is followed by `shipcraft ci` ok; over the next 5 adopter inits, 0 suites that run no test after `ready` in this layout, and at most 40 s added to `init`.
- **Revert:** a release drops the tries; projects keep the config they have.

**Known limits.**
- Only this layout is tried. A root config that names itself (`test.name`) without defining projects gives every entry that one name, so nothing is tried and the defect stays there (item 71's cases fix that a single shared name runs the probe only). A package with its own vitest config is not tried: from the root its config would be ignored. A single-package project, a workspace whose root config defines projects, jest, Python and Go keep today's `ready`, which proves nothing about their suites. The POC's other five adopters had no such defect; trying every runner costs side effects this item does not take on (`uv run` creating an environment, a suite of minutes).
- `init` now runs up to three of the project's test files per suite. What they write stays in the tree, as with `[build]`'s and item 71's probe, and is not named.
- Three files stand for the suite: a config that breaks only other files is not seen.
- A suite whose sample fails in both places converts, and its failures are left to `red` and `ci`. A real test named exactly like its own file's path is read as a file that did not load.
- A root config that sets `test.root` may convert a suite that `red` then refuses with `setup-unreadable`, which names the cause.
- A package test that reads files relative to the current folder may pass inside and fail from the root; when the whole sample passes from the root and another file does not, `ci` shows it.
- On vitest 2.1 an `--exclude` with an absolute path does not remove a file that the folder argument selects, so the hook of a converted suite may run the package's other files too: slower, with the verdict of today's fallback.
- A test file added later under another folder whose path contains `<dir>/` also runs in the suite.
- The six vitest starts cost more than one: excalidraw's `ci` took 68 s with the five type checks, 31 s with one hand-written suite and no check. A project may join them by hand.

**Current behavior** on the paths this item touches, each marked keep or change:
- `init`'s order: plan, install, hook decision, `raise_min`, `[build]` inference and its run, item 56 and 72's checks, item 71's probe, the language or workspace line, item 71's lines, the writes with their rollback, the `AGENTS.md` block, briefs, the `[build]`, check, local, hook-manager, `--github` and review lines, item 131's and 134's warnings, the closing lines and the CI line. Keep; new: point 1's announcement and the commands of this item come right after item 71's probe, before the language or workspace line and before anything is written; point 2's lines sit among item 71's.
- Item 71's probe: one `npx --no -- vitest list --filesOnly --json` from the root, 60 s of its own, its failure line, its conversions, and nothing it writes removed: keep. With an answer that has a named entry, or is empty, or is unusable, `npx` is called exactly once, as today.
- The suite form and line of a nameless suite, `runs inside its package: its vitest project name is not one shipcraft writes in a command`: keep unless it converts. Change: a suite the root config governs converts even where its package form works today, on a fresh `init` only.
- `ready` and the line after it: keep, except in point 3.
- The config text for suites that do not convert, `write_once`, `.shipcraft/locks/.gitkeep`, hooks and hook managers, `CLAUDE.md`'s import, `shipcraft_min`, exit codes (0; 1 for a refusal with nothing written; 2 with the rollback when a write fails), no run-log row, a kept `.shipcraft.toml` (no probe, no try, `ready` as today), `--lang other` and `--lang node` (one suite at `.`): keep.
- Downstream, for a converted suite: `red`, the hook and `ci` run its command from `.`, and `red` and `ci` (never the hook) its check from `.` before the tests, `cd ./<dir> && npx --no -- tsc --noEmit`, with item 71's effects when it fails (exit 1, `ci`'s `no-report` row); its case ids are `<name>:<path from the root>::<test>`; item 154 locks the root `vitest.config.*` and the setup files it names (`setupTests.ts`), which no glob of the suite takes, and `red` prints its `red also locked what vitest reads beside the tests` line with them. For every other suite: keep.
- Standing effects a case may meet while it builds a fixture or goes on to `red` and `ci`: a row in `.git/shipcraft/runs.jsonl` for every hook, `red` and `ci` run, and one per lock `close` closes (none when it closes nothing), with no exit code changed when the append fails; the lock `red` writes; the close mark and the list files under `shipcraft/tmp`, written and removed; `red.log`, `hook.log` and `ci.log`; the closing commit of the post-commit hook; suites run with the caller's `TMPDIR`, in the working tree when it is clean and on a copy when `ci` finds it dirty without `[build]`; `[build]`'s output left in the tree: keep. `init` appends no row.

**Touches.** Read first:
- **The version:** 2.102.0 in section 11 and `nucleo/Cargo.toml`: the cases that read them (`v1-62.version`, `v1-87.version`, `v1-164.docs`, `v1-165.docs`, `v1-166`'s docs case and the others) read the manifest, so none changes.
- **Must keep passing unchanged:** every `v1-71.*` case. Their fake `npx` asserts one call; in each, the answer has a named entry (`v1-71.unnamed`, `null-name`, `number-name`, `unsafe-empty` leave `web` named), is empty of the suite's files with `web` named, or is unusable, or no probe runs, so nothing is tried. Item 51's (`v1-51.*`, a config written before `init`), item 9's (`v1-9.1-*`), item 56's and 72's workspace cases, item 131's, 134's, 147's, 150's and 153's `init` cases (no root vitest config with a workspace, so no probe), item 154's (`v1-154.*`), item 68's and item 25's closing lines, items 12's, 13's and 15a's `init` cases (`v1-12.1-*`, `v1-13.1-*`, `v1-15a.1-*`: checks, commands and rollback, no nameless root config), item 80's (the `install.rs` text), items 132's, 140's, 141's and 155's (their configs are written by hand), and items 116 to 119's structural cases (every file they cap stays at most 600 lines).

**New cases** go in `acceptance/lib/item167.sh`, ids `v1-167.<name>`, profile `node`. A fake `npx` on `PATH`, as item 71's, answers `vitest list` and `vitest run` (canned JUnit by folder and files) and records its arguments, folder and environment; the `real-*` cases use the vitest 2.1.9 the battery's cache already holds. No network. Estimate, about 30:
- **reproduction first**, `real-repro`: excalidraw's shape with real vitest (two packages, root config with `setupFiles: ["./setupTests.ts"]` that sets a global the tests read). `init`, commit, `shipcraft ci --base <base>`: on main today `ci` refuses `suite-red`; after the change both suites have root `.` and the folder command, and `ci` is ok (1);
- `real-red`: on that converted workspace, a new failing test in one package is locked by `red` under that suite's name, and its GREEN commit closes the lock (1); `real-own-config`: a package with its own `vitest.config.ts` that works inside it stays (1);
- `real-red`: on that converted workspace, a new test file with one failing test in one package is locked by `red` under that suite's name, the lock's `files` hold the root config and `setupTests.ts`, and its GREEN commit closes the lock (1); `real-own-config`: a package with its own `vitest.config.ts` keeps its form, and no command runs for it (1); `real-shared-folder`: `packages/api` beside `old/packages/api`: `api` is barred by the folder list (1);
- point 1, with the fake: the commands of one suite, their order over two suites (list, root try, inside try, then the next suite), folders, arguments, the environment (three variables absent, `CI=1`), empty stdin (2); a sample of three in byte order out of five, and paths with a space and a quote (1); one named entry: one `npx` call only and no announcement (control) (1); a jest sibling, and a vitest suite with no listed file, are not tried and not counted in the announcement (1); no report file is left in `TMPDIR` (1);
- point 2: one case per row of the table (root *red* with each of the three inside results; *no test* and *barred* with *red* or *green* inside; *runs no test*; *not tried* both ways) (9); *no test* by a load failure, a file with no test, an empty report, no report, and `vitest unhandled errors` (one case, five suites) (1); a passing test beside a load failure is *red*, a skipped-only sample *green*, a `classname` changed by a template still a load failure (one case, three suites) (1); the limit: the root try of the first suite and its child hang past 60 s, both are gone, the second suite runs nothing, both are *not tried*, `ready` is printed (1); a signal after a green report is *not tried* (1); `packages/pytest-reporter` and a folder with `[` are barred with no list run (1); a folder with a space, quoted in the command, the check and the globs (1); a checkout under a parent folder named like the package still converts (1);
- point 3: the two lines with one and with two suites, the `npx -- shipcraft` form of `<inv>`, exit 0, files written (2); a second `init` keeps the config, runs no `npx` and says `ready` (control) (1);
- docs: section 3's link after item 71's, section 11's 2.102.0 and the README sentence (static) (1).
