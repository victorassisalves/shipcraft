# Shipcraft 2.0: the contract

Each numbered item's contract is its own file under [`docs/spec/`](spec/), linked from the section it belongs to. A change to an item is written in, and judged against, that item's file together with the sections of this file it names; a new item gets a new file and a link here.

This is the public contract of `shipcraft`: what it guarantees and what each command, config key and refusal means. The acceptance battery in `acceptance/` is the executable contract and fixes the edge cases this text leaves out.

## 1. Guarantee and threat model

**The guarantee.** A test written at RED stays the judge until it passes. The agent that writes the code (the GREEN) cannot make the suite pass by changing, deleting or skipping a locked test, its support files, or the config that says how the suite runs. The git hook checks this on every commit. CI repeats every check, so a commit made with `--no-verify` or an edited hook is caught there. With `[execution] suite_checks` (item 62), CI is `shipcraft/ci`, which re-checks every commit, plus the named GitHub checks, which run the suite; what that leaves uncaught is listed there.

On top of that, every PR goes through two layers before merge: `shipcraft` CI and an executed review by an agent that did not write the code. Each project chooses where each layer runs. A layer that is off says so in its status description on every PR.

**The threat model** is a good-faith agent that makes mistakes or takes shortcuts. It is not an adversary that rewrites `shipcraft`, forges a lock seal or publishes fake statuses through the GitHub API. Every rule follows one principle: when `shipcraft` cannot prove something about the project, it falls back to the slower or stricter path. A failed inference costs time, never a wrong verdict.

## 2. The lock cycle

### RED opens a lock

`shipcraft red` runs the suite and requires it to fail on assertions, not on import or collection errors. It writes `.shipcraft/locks/<id>.json`, one file per cycle, so two branches never conflict. A lock holds:

| Field | Content |
|---|---|
| `format` | The lock format version. A `shipcraft` that does not know it refuses to judge (`lock-format`). |
| `state` | `open` or `closed`. |
| `files` | The SHA-256 of each locked file (tests, support files, `.shipcraft.toml`), by path. In format 3 each value is written `sha256:<64 lowercase hex>`. |
| `cases` | The cases the report showed at RED, skipped ones excluded. |
| `failing_at_red` | The cases that failed at RED, less those that passed in `red`'s second run (item 53). |
| `controls` | Format 5: the cases of the RED's changed test files that passed at RED; the hook runs them too (item 98). |
| `seal` | SHA-256 of the lock with an empty seal. It catches hand edits; it is not a signature. |

**Lock format 3 (item 43).** `red` writes format 3, where every `files` value (tests, support files, runner configs, `.shipcraft.toml`) carries the `sha256:` prefix. In format 2 the value was the bare hex digest, and secret scanners read a 64-character hex value after a path that names `auth`, `access`, `token` or `key` as a leaked credential: gitleaks 8.30.1 with its default rules reported `generic-api-key` twice on one lock in draken-platform#18, and zero on the same lock with the prefix. Paths, case ids and `seal` are unchanged.

- **The seal** is computed as in format 2: SHA-256 of the lock's compact JSON with an empty `seal`, fields in their fixed order and `files` sorted by path, with the `files` values exactly as written (prefixed in format 3). It does not depend on the file's whitespace or key order.
- **Format belongs to each lock.** A binary that writes format 3 reads format 2 and 3 locks, each by its own `format`, at every snapshot it reads: the hook's parent and index, every commit CI walks, both parents of a merge. A format 2 lock is judged as before: its bare values are compared to the digest of the file's bytes. Repositories are never migrated; a tree can hold locks of both formats.
- **Closing keeps the format.** Every path that closes a lock (`close` after the commit, and `check` when it closes) changes only `state` and `seal`; `format` and every `files` value stay as they were. A format 2 lock closes as format 2.
- **Value syntax is part of reading a lock.** A format 3 lock whose `files` value does not match `^sha256:[0-9a-f]{64}$` exactly (no trimming, no case folding), or a format 2 lock with a value that is not 64 lowercase hex characters, is not a valid lock, whatever its seal, state or the files' contents: it is refused like a hand edit (`lock-edited`), where a hand edit is refused today. A lock that is not JSON or not a lock object is handled as today.
- **Versions.** The item raises the binary to 2.3.0, so `init` writes `shipcraft_min = "2.3"`. `red` does not change an existing config: a project with `shipcraft_min = "2.1"` keeps it. A binary older than 2.3 refuses by the first thing it does not support: `shipcraft-min` when the config asks for 2.3, else `lock-format` on a format 3 lock.

The RED is a commit: the one that adds the open lock, with the tests as locked and the suite failing. If a lock file is in the tree but outside the commit, the hook warns with the `git add` command; the warning never changes the verdict. The empty `.shipcraft/locks/.gitkeep` that `init` writes is never warned about (item 48): before item 48 every commit warned that it was outside the commit even when it was committed, because an empty blob in the index also marks `git add -N` (draken-platform, every commit since the install). The exception is only that exact path at the repository root, whoever created it, in any git state (untracked, ignored, `git add -N`, staged, committed), and only while it is empty as the warning's own reader sees it (the effective index's blob for an index entry, a regular file of zero bytes in the tree otherwise); a non-empty or non-regular entry there, and every other path, warn as before. It is dropped before the warnings are ordered and counted, so it takes no line and is not in "and N more". A failed query still prints the one `could not read` warning. One cycle at a time per branch: a new `red` is refused while the branch has an open lock (`lock-open`).

- [A failing group is not a case (item 52)](spec/item-52.md)
- [`red` refuses a vitest file that fails outside its tests (item 170)](spec/item-170.md)
- [Controls in the lock: the hook is the GREEN's check (item 98)](spec/item-98.md)

### What is refused while a lock is open

A commit is refused if:

- a locked file changed (`test-changed`) or was deleted (`locked-file-deleted`);
- `.shipcraft.toml` changed (`config-changed`);
- a hook integration file changed (`hook-config-changed`: lefthook config, `.pre-commit-config.yaml`, `.husky/commit-msg`, `.husky/post-commit`);
- a locked case is missing from the report (`case-missing`) or was skipped (`case-skipped`);
- a case the hook ran fails, even one that passed at RED (`case-broke`): a known failure is never ignored;
- the lock was deleted (`lock-deleted`) or edited outside `shipcraft` (`lock-edited`), except a redo commit (item 46) and a replace commit (item 159);
- the lock arrives `closed` while locked cases still fail (`lock-closed-red`).

Intermediate commits with the suite still red are accepted. When it is safe, the `Next:` line of a lock refusal gives the exact `git restore` command.

- [Redoing the RED (item 46)](spec/item-46.md)
- [Replacing a RED before any GREEN (item 159)](spec/item-159.md)
- [`red` confirms its failures (item 53)](spec/item-53.md)
- [`red` runs the changed test files (item 55)](spec/item-55.md)
- [A new suite reaches the base first (item 59)](spec/item-59.md)
- [`red --redo` runs the changed test files too (item 60)](spec/item-60.md)

### The lock closes by itself

- [The base when `origin/HEAD` is missing (item 66)](spec/item-66.md)
- [A changed support file no longer runs every suite (item 65)](spec/item-65.md)
- [`red` narrows on the commit that installs Shipcraft (item 129)](spec/item-129.md)
- [`red` and the hook keep the runner's output in a file and show its start and end (item 139)](spec/item-139.md)
- [`ci` keeps the runner's output in a file and shows its start and end, except in GitHub Actions (item 149)](spec/item-149.md)

### GREEN may add tests

New tests written during GREEN are not in the open lock. They become contract at the next RED, and CI runs them with the full suite.

### Support files are locked

The globs `init` writes include each language's support files, so GREEN cannot empty a test through a helper: `conftest.py` and test `fixtures/`/`helpers/` (Python), runner config and `__tests__/` (Node), `testdata/` (Go). They are plain globs in the same list as the tests.

- [The files vitest reads beside the tests are locked (item 132)](spec/item-132.md)
- [pytest's own settings are judged by the hook and CI (item 138)](spec/item-138.md)
- [The project code pytest loads as plugins is judged by the hook and CI (item 156)](spec/item-156.md)
- [The files Jest reads beside the tests are locked, and its `package.json` key is judged (item 140)](spec/item-140.md)
- [The config a vitest suite's command makes vitest read is locked (item 154)](spec/item-154.md)
- [Every file a Jest config names is locked, and a relative preset is read like a config (item 155)](spec/item-155.md)
- [Commits the hook did not judge are checked by `post-commit` and named by `status` and `pr` (item 141)](spec/item-141.md)

### What the hook judges

- **Only the commit's content:** the index plus the tree's ignored files (dependencies, `.env`, generated files). An untracked, non-ignored file is left out, as in a clean clone. Changes outside the index never block and never change the result.
- **As a git checkout:** the copy it runs on has `HEAD`, history and `git ls-files`, like a clean clone.
- **Only the RED cases:** every locked file is protected by hash, but the hook executes only the test files that hold `failing_at_red` cases. Each suite's project-wide `check` runs in CI, not in the hook. An error outside the RED files does not block; CI reports it. When cases cannot be mapped to files, the hook runs all locked files but blocks only on RED cases.
- **The config:** a commit that changes `.shipcraft.toml` is validated, even with no lock open.
- **Without the hook's git variables (item 57).** Git runs a hook with `GIT_DIR` and `GIT_INDEX_FILE` set, and in some cases `GIT_WORK_TREE`. In the hook, every suite command `shipcraft` runs (the test command, on a copy or in the working tree) runs with exactly those three variables removed from its environment, whatever their values. They are removed from the shell `shipcraft` starts, so wrappers and their children inherit the cleaned environment. Every other variable is passed on as before, including signing and `GIT_CONFIG_*` settings and section 6's lists. `shipcraft`'s own git reads (the effective index, warnings, the close mark) keep the hook's context, as before.
  - **The index.** When `GIT_INDEX_FILE` names an index other than the repository's own (for example `git commit --only` or `git commit <paths>`), the hook runs the suite on a copy of that index, as it does when something is outside the index. A test that reads the index then sees the commit's content, never the ordinary index.
  - **What a test sees.** A test that runs git in the project finds the repository from its folder, as in a terminal. A test that runs `git init` in a folder of its own, and then works there, works on that repository, not on the project's. Git's upward discovery still applies: a temporary folder inside the project, before its own `git init`, belongs to the project.
  - **`red` and `ci`** are unchanged: they run from the user's shell, and the environment is the user's. A project whose git directory is only reachable through `GIT_DIR` keeps working there as before.

  Wrong-verdict note: since item 14, the hook removed them only when it ran on a copy (something outside the index). When nothing was, the suite ran in the working tree with the hook's variables. A test that ran `git init` in a temporary folder reinitialized the project's repository instead: in a linked worktree it set `core.bare = true` in the shared config, and every later git command in the worktrees failed (`fatal: this operation must be run in a work tree`). Found on 2026-10-28 by Shipcraft's own battery, at the first RED commit of the dogfooding trial (item 56). The battery should have caught it, but no case ran a suite that uses git through the hook's direct path.

Edge cases are fixed by the acceptance battery (`acceptance/`).

### What CI re-checks

`shipcraft ci --base <ref>` checks every commit of `<base>..HEAD` against the same rules (hashes, lock state, config, integration files). On HEAD only, it runs `[build]`, each suite's `check`, then the full suite. It does not install dependencies. It also refuses a green suite with a lock still open (`lock-not-closed`: the hook was skipped) and a failing suite with no open cycle (`suite-red`: this is where an old test broken by GREEN shows up; when every case a suite reported is a file or package that did not load, the refusal says that suite ran no test, item 168), and a suite that has test files and ran no test, unless the range itself changes that suite in `.shipcraft.toml` (`suite-empty`, item 171).

## 3. Commands

Each command is `shipcraft <command>`. Exit codes, unless the row says otherwise: `0` success, `1` refusal (section 7), `2` failure (`shipcraft` could not do its job, or invalid arguments; the message starts with `shipcraft: error:`).

| Command | What it does |
|---|---|
| `--version` | Prints `shipcraft <X.Y.Z> (<12-char commit>)`, in any folder. |
| (no arguments) | Prints usage, exit `0`. |
| `init [--lang python\|node\|go] [--github]`, `init --lang other --command <cmd> --glob <glob>... [--github]` | Sets up the project (below; `other`, item 67). |
| `red [--redo] [--base <ref>] [--all]` | Runs the RED's changed test files, or every suite when it cannot narrow safely (item 55), requires assertion failures, reruns the failing cases once and does not lock those that pass (item 53), does not lock a failing case of a test file the RED did not change while one of its own fails (item 81), writes an open lock; `--redo` rewrites the branch's open lock (item 46). Refuses `lock-open`, `install-not-committed` (item 80), `red-already-passes`, `error-before-assertions`, `group-failed`, `file-failed` (item 170), `red-not-reproduced`, `no-report`, `suite-without-tests`, `build-failed`. |
| `check [--commit-msg <file>]` | The hook: judges the commit against the open locks and closes them when the RED cases pass. With `--commit-msg` it judges the final index and writes a close mark instead of the lock (`mark-failed` if it cannot). |
| `close` | The `post-commit` half of the `commit-msg` route: if the mark matches the commit just made, adds one commit that only flips the lock to `closed`. On failure it changes nothing and says to rerun it. Then, for a commit the hook did not judge while a lock is open, checks it against the locks without the suite and says so (item 141). Always exits `0`. |
| `ci --base <ref> [--pr]` | CI (section 2). `--pr` allows the docs-only path (section 5). `ci` publishes no status (item 44). |
| `export --base <ref> <branch>` | For a project that does not use Shipcraft: writes `<branch>` with the commits of `<ref>..HEAD` without Shipcraft's files and without the commits that change only them, and names what it left out (item 135; `AGENTS.md` and `CLAUDE.md` keep everything but Shipcraft's block, item 142). Changes nothing else. Refuses `export-uses-shipcraft`, `export-lock-open`, `export-merge`, `export-branch-exists`, `export-empty`. |
| `pr [--title <t>] [--body <file>] [--merge]` | Pushes (`--force-with-lease`), opens or updates the PR, runs the layers, posts statuses and summary (section 5). Refuses `pr-not-on-branch`. Exit `0` is guaranteed only when every layer passed or is off. With `--merge`, once every layer passed it then attempts the merge exactly as `merge <pr>`, whose own gate decides the result (item 110); its `gh` calls name origin's repository (item 144). |
| `review` | Reviews local HEAD and prints the verdict; publishes nothing. Exit `0` on approval; refuses `review-changes-requested`, `review-error`, `review-off`. |
| `review --pr <n>` | Reviews any PR in an isolated copy and publishes `shipcraft/review` and a comment. Refuses `pr-from-fork`. |
| `merge <pr> [--no-review "<reason>"]` | The merge gate (section 5). Refuses `pr-not-open`, `merge-without-ci`, `merge-without-review`, `no-review-without-reason`. Its `gh` calls name origin's repository (item 144). |
| `status` | Prints the layers, review agent (none when review is off, item 73), hook state, whether `AGENTS.md`'s block is this version's (item 89), open locks, the commits with a lock open that the hook did not judge (item 141, only when there are some), a line naming `export` when `origin/<default branch>` has no `.shipcraft.toml` (item 142), and one line with the real branch protection level. |
| `uninstall [--dry-run]` | Removes what `init` wrote, in the working tree and the hooks folder only (item 143): the config, the briefs and locks, Shipcraft's block in `AGENTS.md` and `CLAUDE.md`, its plain git hooks, its lines in husky and pre-commit files and its commands in a lefthook file (item 148). Copies everything first to `.git/shipcraft/uninstalled/`, leaves a Shipcraft block or hook line edited by hand and names it, and prints the commit to make. `--dry-run` prints the same and changes nothing. Refuses `uninstall-lock-open` and `uninstall-unexpected-shape`. |
| `report [--json] [--since <tag>] [--github]` | Prints the flow's numbers per lock and per day from the run log (section 8, item 38), with DORA from git (item 76); `--github` fills the waiting and merge times from GitHub (item 79). Reads only; refuses only bad arguments and a `--since` that is not a release. |
| `report --findings [--json] [--since <pr>]` | Prints the Blocking findings of the review comments on merged PRs, grouped by class, as the ledger `docs/review-findings.md` (item 121). Reads GitHub through `gh` only; refuses only bad arguments. |
| `escape add --from <text> --repro <path> --class <text> [--found-on <rev>]` | Records an escaped defect (found after its change merged) in `.shipcraft/escapes/<n>.toml`, for the caller to commit (item 164). Measurement only. |
| `escape close <n> --suite <path> --test <name> \| --lint <rule> \| --contract <file> --section <section> \| --item-logic <reason>` | Closes an escaped defect by naming the mechanism that stops it from coming back; refuses with none (`escape-no-mechanism`) (item 164). |
| `report --escapes [--json]` | Counts the escaped defects per 10 merged PRs, open and closed, by mechanism and by class (item 164). Reads only; exit 0. |

`init` writes no run-log row; `red` and `close` write one each (item 38).

Every `gh` call a command makes names origin's repository (`GH_REPO` and `GH_HOST`) when origin's fetch URL reads as one, except item 130's `gh repo view <url>`, which names the URL it checks (item 151).

### `init`

`init` decides everything before it asks or writes. A refusal leaves the tree as it was; a write that fails midway is rolled back.

- **Language:** `pyproject.toml` or `requirements*.txt` is Python (pytest), `package.json` with vitest or jest is Node, `go.mod` is Go (gotestsum); `--lang` overrides. Workspaces (`pnpm-workspace.yaml`, `package.json` `workspaces`, `go.work`) get one `[[suite]]` per package with tests.
- **Config:** writes `.shipcraft.toml` with the test command, globs, `check` (`tsc --noEmit`, except for a tsconfig that checks no file, item 56; or `go vet`), `[execution]`, `[roles]`, `shipcraft_min` and, when it applies, `[build]`. Every `npx` it writes puts `--` before the tool's arguments.
- **Review:** `init` asks nothing. With an agent installed it writes `review = "local"` and the first one found in `[roles] review`, and says that the diff goes to that agent's provider and how to turn review off. With none installed, review is `off` and it says how to enable it.
- **AGENTS.md:** `init` creates `AGENTS.md` with a short block (marked `<!-- shipcraft -->`) telling agents the RED/GREEN workflow, or appends the block once to an existing file. A symlink or a failed write is left alone with a notice; it never fails the init. The block is the text `current_block()` builds in `nucleo/src/init/agents.rs`, in the form `agents_text(local)` picks.
- **Hook:** there is one route: `shipcraft check --commit-msg` in `commit-msg` and `shipcraft close` in `post-commit`, so the hook sees the index after formatters ran. `init` integrates only when it can prove which configuration runs the hook:
  - plain git: shipcraft's own `.git/hooks/commit-msg` and `.git/hooks/post-commit`;
  - lefthook: the two commands in the lefthook file's `commit-msg` and `post-commit` blocks;
  - husky 9 and the pre-commit framework: the two commands in their files;
  - hooks wired by hand: `commit-msg` and `post-commit` calling shipcraft where git runs them, kept as they are (item 153).

  Anything `init` cannot prove (another tool's hook, `core.hooksPath` elsewhere, two hook managers, flow-style YAML, symlinks) refuses with `foreign-hook`; no `foreign-hook` refusal tells the owner to write hooks by hand, and `init` keeps hooks wired by hand once both call shipcraft (item 153). Edge cases are fixed by the acceptance battery (`acceptance/`).
- **GitHub:** `init` never writes a workflow. With `--github` it marks `shipcraft/ci` and, when review is on, `shipcraft/review` as required checks where GitHub offers branch protection.

- [`init` for a project of any language (item 67)](spec/item-67.md)
- [`init` writes no check that checks nothing (item 56)](spec/item-56.md)
- [No per-suite `tsc --noEmit` where `[build]` type-checks the suite's folder (item 72)](spec/item-72.md)
- [`init` for a project-local install (item 58)](spec/item-58.md)
- [Onboarding the coding agents (item 61)](spec/item-61.md)
- [The block carries the flow's rules, and `init` installs the phase briefs (item 68)](spec/item-68.md)
- [`init` is the required next step after install (item 69)](spec/item-69.md)
- [A path when a phase's session cannot be started (item 70)](spec/item-70.md)
- [`red` and the commit run outside an agent's sandbox (item 74)](spec/item-74.md)
- [`report` with DORA (item 76)](spec/item-76.md)
- [`red` warns when it locks on the default branch (item 100)](spec/item-100.md)
- [`report` reads the project's release tags (item 99)](spec/item-99.md)
- [Fix data in the lock (item 75)](spec/item-75.md)
- [`fixes_release` names the project's own release tags (item 105)](spec/item-105.md)
- [A project whose release tags have no `v` (item 137)](spec/item-137.md)
- [The release publishes the binaries CI tested (item 78)](spec/item-78.md)
- [`--local-build` reuses the battery GitHub ran on the same commit (item 106)](spec/item-106.md)
- [Workspace suites run from the root when the root vitest config defines the projects (item 71)](spec/item-71.md)
- [`init` tries the package suites a nameless root vitest config governs (item 167)](spec/item-167.md)
- [`status` says review off, and `pr`'s CI wait prints each state change (item 73)](spec/item-73.md)
- [`red` refuses when the install is not committed (item 80)](spec/item-80.md)
- [`red` does not lock a failure in a test file the RED did not change (item 81)](spec/item-81.md)
- [The review lists every Blocking item it reproduces (item 82)](spec/item-82.md)
- [`report --github` fills the waiting and the merge time from GitHub (item 79)](spec/item-79.md)
- [`report`'s text output is readable (item 83)](spec/item-83.md)
- [The flow rules `init` writes are matched to risk (item 84)](spec/item-84.md)
- [Cleanup after the merge: a rule in the block and a line from `merge` (item 85)](spec/item-85.md)
- [Old tests do not pin the whole block (item 86)](spec/item-86.md)
- [A failed review says why, and a passing failure is tried again (item 87)](spec/item-87.md)
- [`export` makes a branch without Shipcraft's files, for a project that does not use Shipcraft (item 135)](spec/item-135.md)
- [`export` keeps the contribution's own `AGENTS.md` edits, and `status` and the block point at it (item 142)](spec/item-142.md)
- [`uninstall` removes what `init` wrote (item 143)](spec/item-143.md)
- [`uninstall` removes Shipcraft's lefthook commands (item 148)](spec/item-148.md)
- [The block and the briefs say who fixes the stub's interface, and `status` drops "orchestrator" (item 145)](spec/item-145.md)
- [The GREEN can start beside the RED, per project, off by default (item 163)](spec/item-163.md)
- [An escaped defect is recorded, and closes only by naming its mechanism (item 164)](spec/item-164.md)

## 4. Configuration

`.shipcraft.toml` lives at the project root.


- [A Blocking item is reachable, or a risk to data or access (item 88)](spec/item-88.md)
- [A known limit the spec names is a note (item 158)](spec/item-158.md)
- [`status` reads the hooks under `core.hooksPath` (item 101)](spec/item-101.md)
- [`status` says when `AGENTS.md`'s block is not this version's (item 89)](spec/item-89.md)
- [`init` does not need the language when the config already exists (item 90)](spec/item-90.md)
- [`init --lang node` says when vitest is only an assumption (item 91)](spec/item-91.md)
- [`init` on a project with no runner yet (item 131)](spec/item-131.md)
- [Every printed command names the project's invocation (item 146)](spec/item-146.md)
- [`init`'s `[build]` notices say the optional step was skipped, and a React app hears what its first DOM test needs (item 147)](spec/item-147.md)
- [The block and the briefs name the project's invocation, `pnpm exec shipcraft` included (item 150)](spec/item-150.md)
- [`init` and `status` with husky 7 or 8 and with prek (item 133)](spec/item-133.md)
- [Hooks wired by hand (item 153)](spec/item-153.md)
- [`init` runs pytest with the project's Python (item 134)](spec/item-134.md)
- [`init` runs a Poetry project's pytest through Poetry (item 152)](spec/item-152.md)

### Single suite (top level)

| Key | Meaning |
|---|---|
| `shipcraft_min` | Minimum `shipcraft` version, `"X.Y"`. An older binary refuses (`shipcraft-min`). |
| `lang` | `python`, `node` or `go`. |
| `runner` | The runner name (`pytest`, `vitest`, `jest`, `gotestsum`). |
| `test_command` | The test command. `{junit}` is replaced by the report path. |
| `test_globs` | Test and support file globs. These files are locked. Any other file the GREEN must not change, such as the spec the tests were written from, can be listed too: it is protected and never run. |
| `check` | Optional project-wide check (type check, vet). Runs in CI and at RED, never in the hook. A failing check refuses `no-report` with a reason that names the check (item 45). |
| `filter` | Who filters the hook's run (section 6). |

### Sections

| Key | Meaning | Default |
|---|---|---|
| `[[suite]] name` | Suite name. Prefixes its case ids. | the folder |
| `[[suite]] root` | Folder the command runs in. Globs are relative to it. | `.` |
| `[[suite]] command` | Test command, with `{junit}`. | required |
| `[[suite]] check` | Project-wide check for this suite. | none |
| `[[suite]] globs` | Test and support file globs, plus any other file to protect from the GREEN (see `test_globs`). | `[]` |
| `[[suite]] filter` | `"shipcraft"` or `"command"` (section 6). | `"shipcraft"` |
| `[build] command` | Runs once at the root before the first suite (section 6). | none |
| `[execution] ci` | Where CI runs: `local` (this machine, through `shipcraft pr`), `github` (GitHub Actions) or `off` (not run, not required). | `local` |
| `[execution] review` | `local` or `off`. `github` is reserved and refused (`review-github`). | `local` |
| `[execution] ci_timeout` | Local CI time limit, in seconds. | `1800` |
| `[execution] suite_checks` | Names of the project's own GitHub checks that run the suite; only with `ci = "github"` (item 62). | `[]` |
| `[execution] merge` | How `shipcraft merge` merges: `merge` (a merge commit) or `squash` (item 42). | `merge` |
| `[roles] review` | The review agent: `codex`, `claude` or `gemini`, or a table with `agent`, `model` and `effort` (item 64). | first one installed |
| `[roles] red`, `[roles] green` | The agent (string or table, as `review`) the session that starts the RED and GREEN uses for each phase; shown, never run (item 64). | not set |
| `[roles] green_start` | Where the GREEN session starts: `after-red` (from the RED commit) or `beside-red` (beside the RED, in its own worktree, joined to the RED commit; item 163). Read by `init` and `status` only. | `after-red` |
| `[review] spec` | Path of a project spec given to the reviewer. | none |
| `[review] timeout` | Review time limit, in seconds. | `1200` |
| `[review] retry_wait` | Seconds between review attempts after a `Please retry` failure (item 87); `0` turns the retry off. | `120` |
| `[review] after` | When `shipcraft pr` starts the review with `ci = "github"`: `ci` (after GitHub CI passed) or `push` (at once, beside GitHub CI; item 96). | `ci` |
| `[review] guide` | Path of a project file whose text the reviewer gets in its own section of the brief, read at the base commit (item 102). | none |
| `[review] spec_files` | Globs of spec files: each file the change touches that matches is given to the reviewer after `[review] spec`, read at the head commit (item 161). | `[]` |
| `[report] release_tags` | The tags `report` reads as releases: a pattern where `*` matches any run of characters (item 99). | `v<X>.<Y>.<Z>` tags |
| `[findings] builtin_classes` | Whether `report --findings` groups by item 121's built-in classes after the project's own (item 122). | `true` |
| `[[findings.class]] name`, `keywords` | A class of review findings for `report --findings`: its name and the patterns that match a finding's title, tried before the built-in classes (item 122). | none |
| `[machine] slots` | Concurrent local CI and review runs on this machine. | `1` |
| `[pr] warn_lines` | Product lines above which the size line in the PR body (item 103) and the PR summary suggest a split; `init` writes it, and `report` counts PRs against it (item 107). | `500` |
| `[pr] shape_lines` | Fixes the file-size threshold of the shape warning (an integer above 0). | p90 of the project |

### Rules

- **The config is sealed by the lock:** its hash is in `files`, so nobody changes how the suite runs while a lock is open.
- **A PR is judged by the base branch's config** (`origin/<base>` as it is now), not its own. A PR cannot turn off its own review or change its own suite command.
- **A layer that is off is labeled:** its status is published as `success` with the description "off in .shipcraft.toml" on every PR, so the choice is visible, and the merge gate does not require it.
- **`shipcraft_min`:** an older binary refuses, in the hook and in CI, as it does a lock in an unknown format. Two machines never judge one commit differently without warning.
- **Validation:** unknown values, an absolute `root`, or a path or glob with `..` are refused. `.` and empty path components are normalized away.

### Roles per phase (item 64)

Shipcraft runs the review agent itself (`[roles] review`). The RED and the GREEN are written by sessions that the session the user talks to starts, and the lock is what makes them honest. Item 64 lets a project write down which agent, model and effort each phase uses, so the choice lives in the versioned config and not in someone's memory. It also lets the review pick a model and an effort. Shipcraft still starts no RED or GREEN session. Why: on this repository the choice (RED by Codex `gpt-6.1-sol` at medium effort, GREEN by Claude, review by Codex) lived only in private notes, which blocked dogfood step 4.

1. **The keys.** `[roles] review`, `[roles] red` and `[roles] green`. Each is either a string, the agent alone (`"codex"`, `"claude"` or `"gemini"`, as `review` is today), or a TOML table with the keys `agent` (required), `model` and `effort` (both optional). Any TOML spelling of a table is the same value: inline `review = { agent = "codex" }`, a `[roles.review]` section, or dotted keys. The string `"codex"` and the table `{ agent = "codex" }` mean the same thing everywhere. `red` and `green` have no default: absent means that session chooses. `review` keeps its defaults: `init` writes the first agent installed, as a string, and when the key is absent at run time the reviewer is `codex`, as today.
2. **Validation.** It applies wherever the config is read: the hook, `red`, `ci`, `pr`, `review`, `merge` and `status`, each reading the same snapshot it reads today (staged, base or working tree). A refusal is `config-invalid`, and its reason names the exact key path, for example `roles.green.agent` for a table without `agent`, or `roles.red.flavor` for an unknown member. The order: everything that refuses today keeps its place and comes first (parse and structure errors, legacy keys, `shipcraft-min`, item 47's `[execution]` checks). Then come the `shipcraft_min` rule below, and `red`, `green` and `review`, in that order. Within one role: the value's type, then `agent` (missing or unknown), then unknown members in key order, then `model`, then `effort`. Each of these is refused:
   - a value that is neither a string nor a table;
   - an agent that is not `codex`, `claude` or `gemini`;
   - a table without `agent`, or with any key other than `agent`, `model` and `effort`;
   - a `model` or `effort` that is not a string, is empty, or starts with `-`, or that has a whitespace or control character anywhere. These are checked on the decoded TOML string, with Unicode's definitions (Rust's `char::is_whitespace` and `char::is_control`), so U+00A0 and U+0085 are refused;
   - an `effort` not in its agent's list. For `codex`: `minimal`, `low`, `medium`, `high`, `xhigh`. For `claude`: `low`, `medium`, `high`, `xhigh`, `max`, as `claude --help` lists them. `gemini` takes no effort.
   A table form, or `red` or `green` in any form, also needs `shipcraft_min` of `2.20` or more, compared as `shipcraft_min` is compared today. A config that uses none of these is unaffected. Otherwise the config is refused `config-invalid`, and the reason names `shipcraft_min`: older binaries do not know these keys and would judge the project differently. Validation checks the shape only. Whether the model exists, and whether it accepts that effort, is the agent CLI's business: a reviewer that rejects them fails to start, which is a review `error`, as today, and is not retried.
3. **The review uses its model and effort.** With `[roles] review` as a table (read from the base config, as today), the reviewer starts with the model and effort given, and with neither when they are absent (as today):
   - `codex`: `-m <model>` and `-c model_reasoning_effort=<effort>`;
   - `claude`: `--model <model>` and `--effort <effort>`;
   - `gemini`: `-m <model>` (the flag of the gemini CLI's `--model`; it is not installed on the machine where this was written, so the battery checks it with its stub).
   Each one goes before the prompt, as separate arguments. The agent name in the review status, its comment and the row's `agent` stays the agent alone.
   - **Rows.** Every review row that is not reused (the same rows that item 63's `after_green_ci` goes on) gains `model` and `effort`: the strings the config asked for, or `null` when absent. They are not the provider's effective defaults.
   - **Reuse.** An earlier row is a source only when its `agent`, `model` and `effort` also equal this run's. A row without `model` or `effort` (every row from before this item), or with `null`, counts as `null` for each. A row whose `agent`, `model` or `effort` is present but is not a string (or `null` for `model` and `effort`) is never a source. Unreadable logs and lines are handled as today. So when the string form is unchanged, earlier verdicts are still reused, but a change of model or effort reviews again. A reused row records the `model` and `effort` of the row it reused.
4. **The RED and GREEN roles are shown, not run.**
   - `shipcraft status` prints one more line after the layers line, whether review is on or off: `shipcraft: roles: red <role>; green <role>; review <role>`. A `<role>` is the agent, followed by ` (<model>, effort <effort>)`, ` (<model>)` or ` (effort <effort>)` when they are given. An absent `red` or `green` reads `not set (the session that starts the RED and GREEN chooses)` (item 145; `not set (the orchestrator's choice)` before it). `review` is the configured value, or `codex` when the key is absent, as today. The layers line is unchanged.
   - After `shipcraft red` or `shipcraft red --redo` writes a lock, it prints on stdout, after its last line today: `shipcraft: next: the GREEN, in a new session (<green role>, [roles] green)`, or `shipcraft: next: the GREEN, in a new session ([roles] green not set)`. A refusal prints neither line.
5. **What uses the roles.** The lock, the hook, CI and the gate validate `red` and `green` (point 2) but never use them to choose or check who wrote a commit. A session that is not the declared agent is not detected or refused; the lock stays the mechanical guarantee. That session reads the roles from `shipcraft status`, which the `AGENTS.md` block already tells agents to run. The block itself does not change in this item: telling the session the user talks to to start each phase with its role belongs to a later item that changes the block, together with its upgrade path.
6. **Measure and revert.** The metric is false refusals of a valid `[roles]` config across the next 5 items (target 0), plus whether dogfood step 4 is written in `.shipcraft.toml`. The revert is to remove the new keys, or to go back to the string form. Product rollback: the previous release.

- [A failing `check` (item 45)](spec/item-45.md)

## 5. Layers and the gate

**Layer values are checked like `merge` (item 47).** `[execution] ci` and `[execution] review` are checked by the same reader, at the same point and in the same snapshots as `[execution] merge` (item 42): when the text of a `.shipcraft.toml` is turned into a config, after it parses as TOML, by every command and in every snapshot that does so today. Each must be a TOML string equal to `"local"`, `"github"` or `"off"` (exact, no trimming or case folding); an absent key takes its default. Any other value, a non-string included, refuses `execution-invalid`, naming the key and the value, checked in the order `ci`, `review`, `merge`. Nothing else moves: malformed TOML, a malformed `[execution]` table and a bad `ci_timeout` keep `config-invalid`; `review = "github"` passes this check and is refused `review-github` where it is today; a deleted config, `close` (which reads no config) and which snapshot each command judges by are unchanged. Before item 47 only `pr`, `merge` and `status` checked these values, so `shipcraft ci` with `ci = "foo"` passed and printed `CI ok.` with no last line (item 44).

### Where each layer runs

| Value | Meaning |
|---|---|
| `local` | Runs on this machine, started by `shipcraft pr`. No cloud runner, service or key. |
| `github` | Runs in the project's GitHub Actions, from the documented workflow. Nothing runs locally for that layer. |
| `off` | Does not run. The status is `success` with the description "off in .shipcraft.toml", and the gate does not require it. |

With `ci = "github"` and `review = "local"`, `shipcraft pr` waits until CI is green at HEAD (item 62: `shipcraft/ci`, plus every `suite_checks` name) (up to `ci_timeout`) and reviews only on `success`.

- [The suite in the project's own GitHub checks (item 62)](spec/item-62.md)

### `shipcraft pr`

1. Pushes and opens or updates the PR. The PR body is the intent the reviewer receives.
2. Local CI runs `shipcraft ci --base <merge-base> --pr` and publishes `shipcraft/ci` on HEAD.
3. Only if CI passed, the review runs and publishes `shipcraft/review` and a comment.
4. Posts a summary: runs, refusals and time per layer, review tokens, product lines changed (tests, support files, pure renames, lockfiles, binaries and, since item 108, files marked `linguist-generated` excluded), a split hint above `warn_lines`, and a warning for each product file that grows past the project's p90 file size. Warnings never change exit codes or statuses.

**Shipcraft's own files are not product (item 50).** Product lines, the split hint and the shape warning leave out two kinds of path: `.shipcraft.toml` at the repository root, and every path that starts with `.shipcraft/` from the repository root. Paths are the repository-relative paths git prints, matched literally byte for byte; the working tree, the current directory and suite roots play no part, so `packages/web/.shipcraft.toml` is still product. Classification uses the HEAD path, as in item 24, so a file renamed into `.shipcraft/` leaves the count: the `.shipcraft/` folder is reserved for Shipcraft. The shape warning drops these paths from its candidates and from its p90 population before reading any blob and before the 20-file minimum, so an excluded blob that cannot be read never makes the shape unmeasured; an explicit `[pr] shape_lines` still applies. The run log's `product_lines` and `shape_warnings` carry the new values; old rows are not rewritten. Hook integration files (item 40 protects them for docs-only PRs) stay product here. Like every warning, this changes no exit code, status or verdict.

Wrong-measurement note: since 2.0.0 (items 11 and 24) each lock counted as product, and a lock grows with the number of cases, not with the change. Found in draken-platform, where every PR from #18 to #23 got the split hint because of its locks (PR #23: 655 of its 672 "product lines" were the lock) and PR #24 got a shape warning naming its own lock. The spec review of item 11 should have caught it: its exclusion list named package managers' lockfiles and never Shipcraft's.

**`ci` publishes no status (item 44).** `shipcraft ci` never publishes a status, with or without `--pr`, because it cannot prove that its base is the PR's base or that it ran on the pushed HEAD. An executed CI result reaches `shipcraft/ci` only through `shipcraft pr` (local CI) or the documented GitHub workflow; `pr` still publishes the off-layer status of section 4. In draken-platform#18 an agent ran `shipcraft ci --base origin/main --pr` and `shipcraft review --pr 18` by hand, read "CI ok", and `shipcraft merge` refused for lack of `shipcraft/ci`.

So whenever `ci` exits `0` (suites green, docs only, an empty range, or an accepted open RED cycle), the line `shipcraft: CI ok.` is followed on stdout by exactly one more line, the last, with no blank line, chosen by the `ci` value of the config this run judges by:

| `ci` | Last line |
|---|---|
| `local` | `shipcraft: ci publishes no status; shipcraft pr runs CI and publishes shipcraft/ci on HEAD.` |
| `github` | `shipcraft: ci publishes no status; the GitHub workflow publishes shipcraft/ci on HEAD.` |
| `off` | `shipcraft: ci publishes no status; with ci = "off", shipcraft pr publishes shipcraft/ci as off.` |

Nothing else changes: refusals and errors print no such line, and exit codes, stderr, the run log and every status stay as they are. Inside `shipcraft pr` the line is the last of the CI child's output; `pr`'s own lines follow as before.

**Docs-only PRs (item 40).** With `--pr`, a PR is docs only when the diff from the merge-base to HEAD is not empty and every entry is a regular file added, modified or deleted (a rename counts as both paths; no link, submodule, mode or type change) whose path is a `*.md` file at the repository root or anything under the top-level `docs/`, and none of those paths is protected (a test or support file of any suite, `.shipcraft.toml`, `.shipcraft/`, hook integration files), and no lock is open at HEAD, and every suite's `root` is a chain of folders of HEAD's tree (no link, file, submodule, missing path, `..` or absolute root; without that, shipcraft cannot tell which `.md` a suite reads as a test). Then CI still checks every commit, skips `[build]`, `check` and the suites, and prints exactly one line, `docs only: the suites do not run`. Any doubt runs everything. There is no config: a `.md` outside the root and `docs/` (for example one embedded in the code) always runs the suites. Every `ci` row of the run log has `docs_only` (`true` or `false`).

- [The size line in the PR body (item 103)](spec/item-103.md)
- [`init` writes the size limit, and `report` counts PRs against it (item 107)](spec/item-107.md)
- [Generated files are not product lines (item 108)](spec/item-108.md)
- [`pr` warns about new npm dependencies (item 115)](spec/item-115.md)
- [`report` counts the `suite-red` runs that went green on the same commit (item 109)](spec/item-109.md)
- [`report` counts the review rounds each PR needed (item 112)](spec/item-112.md)
- [`report --github` counts the Blocking findings of each reviewed PR (item 113)](spec/item-113.md)
- [`report --github` counts the red runs of the suite checks (item 114)](spec/item-114.md)
- [`report` reads each merged PR, by week and by size, and suggests a size limit (item 120)](spec/item-120.md)
- [`report --findings` prints the review findings ledger (item 121)](spec/item-121.md)
- [`report --findings` groups findings by the project's own classes (item 122)](spec/item-122.md)
- [`report` shows the suite-red runs that went green on the same commit, by week (item 123)](spec/item-123.md)
- [`report` counts merges as deploys when the project tags no release (item 124)](spec/item-124.md)
- [`report --since` starts from a merge in merge mode (item 125)](spec/item-125.md)
- [`report --findings` reads numbered and Portuguese Blocking headings (item 126)](spec/item-126.md)
- [`report` splits the review numbers by the markers RED commits carry (item 127)](spec/item-127.md)
- [`ci`, `pr` and `merge` say when the base has no config (item 128)](spec/item-128.md)
- [`red`, `status` and `report` stop printing three false lines (item 136)](spec/item-136.md)
- [`report --github`'s code split into modules (item 119)](spec/item-119.md)
- [The config's code split into modules (item 118)](spec/item-118.md)
- [`init`'s code split into modules (item 117)](spec/item-117.md)
- [`report`'s code split into modules (item 116)](spec/item-116.md)
- [`pr --merge` merges when the PR is ready (item 110)](spec/item-110.md)
- [`pr` checks origin before it pushes, and `pr` and `merge` refuse with no origin (item 130)](spec/item-130.md)
- [`pr` and `merge` open, read and merge the PR in origin's repository (item 144)](spec/item-144.md)
- [Every `gh` call names origin's repository (item 151)](spec/item-151.md)

### The review

- **A separate session:** always a fresh session of the `[roles] review` agent, without the author's context. It is a different agent even with the same model. The brief is built into the binary and carries the project spec (`[review] spec`), the project's review guide when set (`[review] guide`, item 102), the PR body and the raw diff.
- **The verdict is the first line:** `APPROVE at <sha>` or `CHANGES REQUESTED at <sha>`, then `Blocking: N`. Anything else, including a blank line first or text after the sha, is malformed. `APPROVE` gives `success`, `CHANGES REQUESTED` gives `failure`.
- **What blocks (item 88):** a Blocking item is reproduced, breaks the spec or the intent or crashes on valid input, and is reachable or a risk to data or access. Any other reproduced defect is a note. A defect the spec names as a known limit is a note too, whatever its risk ([item 158](spec/item-158.md)).
- **Fail closed:** timeout, quota, a non-zero exit, a reviewer refusal or a malformed verdict give `error` with the reason, never approval. The reviewer runs once per `shipcraft pr`; only a non-zero exit whose reason holds `Please retry` is tried again (item 87). A `pending` status older than the timeout is redone by the next `shipcraft pr`.
- **Reuse:** a verdict is reused when the diff and the PR's text are both unchanged (item 54 added the text). The diff key (`diff_sha256`) is the SHA-256 of `git diff --raw -z --no-abbrev --no-renames --ignore-submodules=none <base> <head>`, as before: every changed file has the same versions on both sides. If the key cannot be computed, the review runs.
- **The PR's text is part of the key (item 54).** The brief carries a title and a body, so a verdict is reused only when they are the same too.
  - **The text key.** `text_sha256` is the SHA-256 of the title's UTF-8 bytes, one NUL byte, then the body's UTF-8 bytes: the same title and body this run's brief receives, before the brief's own substitutions (an empty body is the empty string, not the brief's placeholder). For a PR they are the decoded JSON strings `gh` returned, with no trimming or newline or Unicode normalization; for `review` without a PR, the title and body it builds today (its rows get the key; whether it reuses is unchanged: it runs every time). If the title or body could not be read (a failed call, a missing, null or non-string field), there is no text key: the review runs and its row has no `text_sha256`. How the review behaves when the text cannot be read is unchanged.
  - **Lookup.** As today, the newest earlier `review` row in the run log that ran a reviewer (not `reused`, result `passed` or `refused`) and whose keys match gives the verdict. It now needs both `diff_sha256` and `text_sha256` equal to this run's; a row whose `text_sha256` is missing or is not 64 lowercase hex characters (every row written before item 54) is never a source, so the first review after the upgrade runs once. Matching is by exact keys only: if the text goes back to an earlier version, that version's verdict can be reused, as a diff that goes back already can.
  - **Rows.** Every `review` row with a text key records it in `text_sha256`, a reused one included; a row without one omits the field. `diff_sha256` keeps its meaning. The reused status, its description, `reused: true` and the round counting are unchanged.
  - **Why.** On draken-platform#29 (head a8bb3ef) the review refused because the code disagreed with a rule written in the PR body; after the body was fixed with `gh pr edit`, `shipcraft review --pr 29` answered `verdict from a8bb3ef reused (same file versions)`, and only a docs commit (3a5ea1c) made it review again. Wrong-measurement note: since 1.0 (item 4, rule 4), the key covered the diff only while the brief also carried the PR text.
  - **Known limits.** Statuses belong to the head commit: editing the PR's text after an approval does not by itself undo `shipcraft/review` (run `shipcraft review --pr <n>` again; `shipcraft merge` reads the status as before), and two PRs with the same head share one status. The text is read when the brief is built, so an edit made after that (during a long CI run) is not seen by that review. The project spec (`[review] spec`) is in the key only through the diff.

- [The review after a green CI (item 63)](spec/item-63.md)
- [The review beside GitHub CI (item 96)](spec/item-96.md)
- [The project's review guide (item 102)](spec/item-102.md)
- [The review gets the spec files the change touches (item 161)](spec/item-161.md)
- [A `suite-red` row names the failing cases (item 97)](spec/item-97.md)
- [`ci` says when a suite ran no test (item 168)](spec/item-168.md)
- [`ci` refuses a suite that has test files and ran no test (item 171)](spec/item-171.md)
- [Shipcraft's own lint and format check (item 111)](spec/item-111.md)
- [The acceptance battery writes no git config outside its work folder (item 157)](spec/item-157.md)
- [The repository releases on its own, and the battery's status goes to origin (item 162)](spec/item-162.md)

### The merge gate

`shipcraft merge <pr>` merges only with `shipcraft/ci` and `shipcraft/review` at `success` on the PR's current HEAD; an off layer is not required. `--no-review "<reason>"` waives the review, never CI, and records the reason in the PR and the run log. Where GitHub offers branch protection, `init --github` makes both statuses required; otherwise `shipcraft merge` is the gate, and `shipcraft status` says so. `shipcraft ci` on the default branch warns, with exit `0`, about each merge that bypassed the gate, and records it as an `escape`.

**Squash merge (item 42).** Three points:

1. **The key.** `[execution] merge` is `"merge"` (a merge commit, the default when the key is absent) or `"squash"`. Any other value, a non-string included, refuses `execution-invalid` wherever the config is read, like `[execution] ci`. `shipcraft merge` reads it from the same config as the gate reads which layers are on (the PR base's `.shipcraft.toml`), so the PR cannot change how it is merged.
2. **The merge.** With `"squash"`, `shipcraft merge` checks the same gate, posts the same `--no-review` comment and then runs `gh pr merge <pr> --squash` without a title or body of its own: the repository's GitHub settings decide them. The `merge` row is written only after `gh` succeeds, as today, with the same fields (`commit` is still the PR head) plus `method`: `"merge"` or `"squash"`. Refusals before the merge write no `method`. Older rows without `method` stay valid for every reader.
3. **The default branch after a squash.** A squash puts the PR on the base as one commit, so a lock that the PR opened and closed arrives there already closed, with no commit holding it open. `shipcraft ci` on the default branch accepts that commit when GitHub reports it as the `merge_commit_sha` of a PR (`commits/<sha>/pulls`, the reader the escape check already uses) that went through the gate as the escape check judges it: its head had every required status in `success`, or the review status was waived by the `--no-review` comment while `shipcraft/ci` was in `success`; the locked cases are not run at that commit. In any other case, including when GitHub cannot be read, the closed lock is refused `lock-edited` as today. On a PR branch nothing changes: a lock still has to be opened by a RED commit and closed by a later one.

What squash gives up: the base's history keeps no RED commit. The PR's `shipcraft ci` checked every PR commit's locks, hashes and config, and ran the suite on the PR head only (section 2); after the squash only that evidence and the run log remain.

The escape check of `shipcraft ci` on the default branch reads every first-parent commit of `<base>..HEAD` (`git rev-list --first-parent`), not only merge commits, whatever the config says. A commit GitHub reports as a PR's `merge_commit_sha` is judged by the statuses and the `--no-review` comment exactly as before, whether it was merged by `shipcraft merge` or by GitHub's button; so a PR squashed through the button without the gate is now warned of and recorded as an `escape`. A commit no PR merged (a direct push) is not judged, as before. If `gh` fails, the check prints the warning it prints today and stops; a missing `<base>` (a shallow clone) skips the check, as today.

Known limits kept by item 42: a `--no-review` comment exempts the PR's later heads too; and the merged tree is not tested when the base moved after the PR's CI. Each applies to both methods.

### Fork PRs

Fork PRs are refused (`pr-from-fork`): code from outside the project is outside the good-faith model.

### The per-machine queue

Local CI and local review share one queue per machine, across all projects, with at most `[machine] slots` queued runs at once (default 1; the machine file `$XDG_CONFIG_HOME/shipcraft/config.toml` wins over the project). A waiting run prints its position and what is running. A run that exceeds its timeout (`[review] timeout`, `[execution] ci_timeout`) is stopped, its status becomes `error` and the slot is freed. The hook does not queue.

**Docs-only PRs skip the queue (item 41).** With `[execution] ci = "local"`, `shipcraft pr` applies item 40's rule to the base tip and HEAD it passes to its CI, before it asks for a slot. If the PR is docs only, its local CI starts without touching the queue: it takes no slot, waits for none and prints no queue line, and `ci_timeout` still applies. In every other case, including when the rule cannot be applied, the CI queues as before. This judgment only decides whether to queue. The CI child still judges the PR itself and checks every commit, as item 40 says, and its verdict, status and run-log rows are unchanged. The review queues as before, docs only or not. The `[machine] slots` cap counts queued runs only, so one of these CI runs can run beside a queued run. Every `pr` row of the run log has `queue_secs`. It is a non-negative integer: the seconds from asking for the CI slot until getting it or failing, rounded down. It is `0` when the CI skipped the queue, and `null` when no local CI was attempted (`ci = "github"` or `"off"`). The review's wait is not counted.

## 6. Monorepo and runners

### `[[suite]]`

Each suite's `command` runs in its `root`, and its globs are relative to `root`. Case ids in the lock are prefixed with the suite name (`<name>:`). The top-level form counts as one suite. `red` refuses a suite that has failing cases but locks no file (`suite-without-tests`), so a wrong root never opens an empty lock.

### Any runner: the RED cases as files

`shipcraft` filters pytest, vitest, jest and Go itself. For any runner, the hook gives each suite command two variables, each the absolute path of a temporary file with NUL-terminated entries, deduplicated, in byte order:

- `SHIPCRAFT_CASES`: the RED case ids of that run (`classname::name`, or `name`), without the suite prefix;
- `SHIPCRAFT_FILES`: the absolute paths of the RED test files, set only when every RED case maps to a file.

A variable is set only when its list is not empty. Every other command `shipcraft` runs gets neither (the exceptions are `red`'s narrowed first run, item 55, which gets `SHIPCRAFT_FILES` only, and `red`'s second run, item 53, which runs as the hook does), even when inherited, so a stale value never narrows a suite. The command decides whether to use them. A RED case it does not select is `case-missing`.

Every suite command `shipcraft` runs also gets `SHIPCRAFT_STEP`, a literal value naming the step that runs it: `hook` (`shipcraft check`, the hook's run), `red-narrowed` (`red`'s narrowed first run, item 55), `red` (every other suite run of `red`, item 53's second run included) or `ci` (`shipcraft ci`), whether or not a list variable is set. No other command `shipcraft` runs gets it, even when inherited. A command can narrow the hook alone with it (item 165).

In a run of the whole suite (`ci`'s, and `red`'s full first run) every suite command also gets `JEST_JUNIT_REPORT_TEST_SUITE_ERRORS=true`, in place of an inherited value, so `jest-junit` reports a test file that does not load as a failing case instead of leaving it out (item 169). A value the command sets itself wins.

- [The suite command learns which step runs it (item 165)](spec/item-165.md)
- [A jest test file that does not load fails the suite (item 169)](spec/item-169.md)

**cargo-nextest ids map to their files (item 166).** For a command `shipcraft` does not recognize, where neither the dotted nor the path reading gives a single map, an id `<package>::<binary>::<test path>` (nextest's JUnit) maps to the one locked file of that binary that declares `fn <last part of the test path>`: the binary's root `<dir>/tests/<binary>.rs` or `<dir>/tests/<binary>/main.rs`, whose `<dir>/Cargo.toml` names that package and declares no test targets of its own, or a module file under `<dir>/tests/<binary>/`. Unit tests in `src/` map to no file and keep the full run.

- [cargo-nextest case ids map to their test files (item 166)](spec/item-166.md)

**vitest names the RED files (item 51).** Wherever the hook adds its vitest exclusions today (`filter = "shipcraft"` and a command it recognizes as vitest, exactly as before), it now also appends each RED test file as a positional argument: the same files, in the same judged checkout and the same absolute form as `SHIPCRAFT_FILES`, one shell-quoted argument per distinct file, in byte order, at the same place as the exclusions. Nothing else changes: the exclusions stay as they are (every present non-RED test file of the suite), the command's own file arguments are handled as before, `filter = "command"` is untouched, and when some RED case does not map to a file no positional argument is added (the hook runs all locked files, as before). Verdicts are judged as before: a RED file's cases block; any other file that runs is judged like the files the fallback runs today.

Why: in a vitest workspace (for example a `vitest.workspace.*` file, or `test.projects` in the root config) a command-line `--exclude` does not reach the workspace's projects, so with the exclusions alone every test file ran. On an adopter project (vitest 2.1.9, 1360 locked files) the hook took 214 and 237 s with a lock open, where its refusals took 6 s. A positional argument is vitest's filter on the file path, so the absolute path keeps every project to the RED files; a file whose path contains a RED file's path also runs. Shipcraft does not read the vitest config: the arguments are added whether or not the project is a workspace. Known limits, the same as the exclusions': a command whose vitest call is not the last word (a wrapper script, `&& ...`, a trailing comment, `npm run` without `--`) does not receive them; vitest flags that narrow further (`--project`, `-t`) keep narrowing. Wrong-measurement note: since 2.0.0 (item 13); found on an adopter project; the battery should have caught it, but its vitest fixtures have no workspace.

### `filter`

`filter = "shipcraft"` (the default) lets `shipcraft` add its own filter for the runners it knows. `filter = "command"` runs the command as written. The two never stack.

### `[build]` for TypeScript project references

`[build] command` runs once at the root before the first suite, in `red` and in `ci` on a clean tree or fresh clone. CI builds only HEAD. The build never runs on the hook's copy; the hook uses the build output already in the tree. `ci` with `[build]` on a dirty tree refuses (`build-dirty-tree`), and a failing build refuses (`build-failed`) before any suite.

`init` (except `--lang other`, item 67) writes `[build]` when a tracked `tsconfig.json` at the root or in a workspace package has `references` or `composite: true`: `npx --no -- tsc -b` followed by those folders, alphabetically. It runs the command first and writes it only if it succeeds; otherwise it says why and still exits `0`. Every such notice, and the ones for a tracked tsconfig or manifest its parser does not read or a glob it does not understand, is a skipped optional step (`shipcraft: skipped the optional [build] step: ...`, `Why:`, `Next:`; items 131 and 147), never `shipcraft refused:`; an absent or untracked one is silent, and a git error reading the index fails `init` (exit 2).

## 7. Refusals

Every refusal ends with three lines, then exit code `1`:

```
shipcraft refused: <what happened>
Why: <the practice behind the rule>
Next: <how to go on>
```

Output from a project command that `shipcraft` passes through always ends before the refusal starts on a new line. Each refusal has a code, recorded in the run log when the command writes a row; a `pr` or `merge` refusal before its row exists (`pr-not-on-branch`, item 130's `no-origin`, `origin-not-writable` and `origin-unverified`) writes none.

| Code | Meaning |
|---|---|
| `build-dirty-tree` | `ci` with `[build]` on a tree with changes outside HEAD. |
| `build-failed` | The `[build]` command failed. No suite ran. |
| `case-broke` | A case the hook ran, which passed at RED, now fails. |
| `control-failed` | A control of the lock (a case that passed at RED in a test file the RED changed) does not pass in the hook (item 98). |
| `case-missing` | A locked case is missing from the report. |
| `case-skipped` | A locked case was skipped. |
| `config-changed` | `.shipcraft.toml` changed with a lock open. |
| `config-invalid` | `.shipcraft.toml` is not a valid config. |
| `error-before-assertions` | At RED, the suite errored before any assertion (import, collection). |
| `escape-no-mechanism` | `escape close` with no mechanism named (item 164). |
| `escape-not-closed` | `escape close` on a record that is missing, unreadable or closed already, or that cannot be written (item 164). |
| `escape-not-recorded` | `escape add` whose found-on revision is not a commit, or whose record cannot be written (item 164). |
| `execution-invalid` | An `[execution] ci`, `review` or `merge` value `shipcraft` does not know (items 42 and 47), or a `suite_checks` value item 62 refuses. |
| `export-branch-exists` | `export` to a branch that exists (item 135). |
| `export-empty` | `export` with no commit that changes a file outside Shipcraft's files (item 135). |
| `export-lock-open` | `export` while HEAD has a lock that is not closed (item 135). |
| `export-merge` | `export` over a range with a merge commit (item 135). |
| `export-uses-shipcraft` | `export` when the base has `.shipcraft.toml` or `.sc2.toml` (item 135). |
| `file-failed` | At RED, a failing case is a vitest test file that failed outside its tests (it did not load, or a top-level hook or assertion failed), not a test (item 170). |
| `foreign-hook` | `init` cannot prove which hook runs, or another tool owns it. |
| `group-failed` | At RED, a failing case is a vitest `describe` block whose `beforeAll` failed and whose tests were skipped, not a test (item 52). |
| `lang-multiple` | `init` found more than one language, and no `.shipcraft.toml` exists (item 90). |
| `lang-unknown` | `--lang` names an unsupported language, or `--lang other` without a valid `--command` and `--glob` (item 67). |
| `lang-unrecognized` | `init` found no known project file, and no `.shipcraft.toml` exists (item 90). |
| `hook-config-changed` | A hook integration file (lefthook, husky, pre-commit) changed with a lock open. |
| `install-not-committed` | `red` or `red --redo` while a file of the install (`.shipcraft.toml`, the briefs, `.shipcraft/locks/.gitkeep`, a tracked hook file) is in the working tree but neither in HEAD nor staged (item 80). |
| `jest-config-changed` | The `jest` key of a `package.json` a Jest suite watches changed with a lock open (item 140). |
| `lock-closed-red` | A lock arrives closed while locked cases still fail. |
| `lock-deleted` | An open lock was deleted. |
| `lock-edited` | A lock was edited outside `shipcraft` (the seal does not match). |
| `lock-format` | A lock in a format this binary does not know. |
| `lock-not-closed` | The locked cases pass at HEAD, but the lock is still open. |
| `lock-open` | `red` on a branch that already has an open lock. |
| `locked-file-deleted` | A locked file was deleted. |
| `mark-failed` | The `commit-msg` route could not write its close mark. |
| `merge-without-ci` | No successful `shipcraft/ci` on the PR's HEAD. |
| `merge-without-review` | No successful `shipcraft/review` on the PR's HEAD. |
| `no-config` | No `.shipcraft.toml` at the project root. |
| `no-git` | Not inside a git repository. |
| `no-origin` | `pr` or `merge` in a repository with no remote named `origin` (item 130). |
| `no-report` | The suite wrote no JUnit report, or its `check` failed before the suite ran. |
| `no-review-without-reason` | `--no-review` without a reason. |
| `origin-not-writable` | `pr` when GitHub says your permission on origin is below write (item 130). |
| `origin-unverified` | `pr` when `gh` cannot say whether you can push to origin (item 130). |
| `pr-from-fork` | The PR comes from a fork. |
| `pr-not-on-branch` | `pr` run without a working branch. |
| `pr-not-open` | `merge` on a PR that is not open. |
| `pytest-config-changed` | pytest's settings (`pytest.ini`, `.pytest.ini`, `pytest.toml`, `.pytest.toml`, the `tool.pytest` table of `pyproject.toml`, `setup.cfg`'s `[tool:pytest]`, `tox.ini`'s `[pytest]`) changed with a lock open (item 138). |
| `pytest-plugin-changed` | A file pytest loads as plugin code (a `conftest.py` the suite watches, or a module a `-p` or `pytest_plugins` name reaches) changed, was added or was removed with a lock open (item 156). |
| `red-already-passes` | The suite passes at RED, so there is nothing to lock. |
| `red-not-reproduced` | At RED, every case that failed passed in the second run (item 53). |
| `redo-drops-case` | A redo would drop a case of the open lock. |
| `redo-mixed` | A redo commit changes a file neither lock protects, the config or a hook integration file. |
| `redo-write-failed` | `red --redo` could not write the new lock; the old one is left as it was. |
| `redo-without-lock` | `red --redo` with no open lock at HEAD. |
| `replace-after-green` | `red --replace`, or a replace commit, after a commit that is neither a redo of the open lock nor a Markdown-only commit (item 159). |
| `replace-alone` | A commit abandons a lock without opening exactly one new lock, or abandons more than one (item 159). |
| `replace-old-format` | `red --replace` on an open lock below format 5 (item 159). |
| `replace-pending` | `red --replace` while the working tree's locks differ from HEAD's (item 159). |
| `replace-without-lock` | `red --replace` with no open lock at HEAD (item 159). |
| `replace-write-failed` | `red --replace` could not rewrite the old lock; the new lock is deleted and the old one is left as it was (item 159). |
| `review-changes-requested` | The reviewer requested changes. |
| `review-error` | The reviewer gave no well-formed verdict. |
| `review-github` | `review = "github"` is reserved and not available. |
| `review-off` | `review` was asked for, but review is off in the base config. |
| `shipcraft-min` | The config requires a newer `shipcraft`. |
| `suite-empty` | `ci`: a suite has test files and its report holds no case, with no open cycle and that suite unchanged by the range in `.shipcraft.toml` (item 171). |
| `suite-red` | The suite fails at HEAD with no open cycle. When every case a suite reported is a file or package that did not load, the text says so (item 168). |
| `suite-without-tests` | At RED, a suite with failing cases matches no test file. |
| `test-changed` | A locked test changed after RED. |
| `uninstall-lock-open` | `uninstall` with a lock in `.shipcraft/locks/` not closed (item 143). |
| `uninstall-unexpected-shape` | `uninstall` on a link, a non-regular file or folder, or a `core.hooksPath` where `init` creates none (item 143). |

## 8. Measurement

Each hook, CI, review and merge run appends one JSON line to `.git/shipcraft/runs.jsonl`. It is local only: never versioned or pushed, shared by all worktrees. Measuring never breaks the command it measures.

| Field | Content |
|---|---|
| `layer` | `hook`, `ci`, `review` or `merge`. |
| `result` | `passed`, `refused` or `error`. |
| `code` | The refusal code, or empty. |
| `secs` | Duration in seconds. |
| `at` | Unix time of the run. |
| `branch`, `commit` | Where it ran. |
| `reason` | The first refusal line, or the `--no-review` reason. |
| `product_lines`, `shape_warnings` | On rows from `shipcraft pr`: product lines, and files that got a shape warning (`null` when there is no threshold). |
| `docs_only` | On `ci` rows: whether the PR was judged docs only (item 40). |
| `suite_in_checks` | On `ci` rows: whether the suite was left to `[execution] suite_checks` (item 62). |
| `failed`, `failed_count` | On `ci` rows that refused `suite-red`: the failing case ids at HEAD (byte order, at most 50) and how many failed in all (item 97). |
| `queue_secs` | On `pr` rows: seconds the local CI waited for a slot, rounded down; `0` when it skipped the queue, `null` without local CI (item 41). |
| `tokens`, `agent`, `pr`, `diff_sha256`, `text_sha256` | On `review` rows: tokens used (or `null`), the agent, the PR, and the two reuse keys (diff, and title and body; item 54). |
| `after_green_ci` | On `review` rows that are not reused: whether the review came after green CI at the same head, with the brief that does not rerun the suite (item 63). |
| `model`, `effort` | On `review` rows: the `[roles] review` model and effort asked for, or `null`; a reused row copies its source's (item 64). |
| `method` | On `merge` rows written by `shipcraft merge`: `merge` or `squash` (item 42). |
| `escape` | `true` on a merge that skipped the gate. |

Besides the refusal codes, `code` can hold run outcomes that are not refusals: `changes-requested` and `reviewer-no-verdict` (review), `timed-out` (local CI), `no-review` and `escape` (merge), and `error` for a failure.

`shipcraft pr` posts the branch's summary from this file.

`shipcraft report` also counts, from the `pr` rows, the PRs above their size limit (item 107, section 5).

`shipcraft report` also counts, from the `ci` rows, the `suite-red` runs that went green on the same commit and the cases they named (item 109, section 5).

`shipcraft report` also reads, per merged PR, its size, review rounds and RED to merge, with a line per ISO week, a size table and a suggested size limit (item 120, section 5).

`shipcraft report` also reads the marker lines (`<word> cases: <value>`) of each merged PR's RED commit and splits item 120's review numbers by them (item 127, section 5).

`shipcraft escape add` records an escaped defect in `.shipcraft/escapes/<n>.toml`, `shipcraft escape close` closes it only with the mechanism that stops it, and `shipcraft report --escapes` counts them per 10 merged PRs, open and closed, by mechanism and by class (item 164).

- [Measuring the flow (item 38)](spec/item-38.md)

## 9. Known limits

These gaps are known and open. The ones marked *CI* are caught by `shipcraft ci`, so they cost a round trip, not an escape.

- With `[build]`, the `tsconfig.json` files are not locked, so a GREEN can change the build graph while a lock is open.
- On a pnpm workspace, the hook's copy resolves internal packages to the working tree, so the hook can judge stale code (*CI*).
- `git commit --amend` on top of the closing commit passes the hook (*CI*).
- `git revert`, `git cherry-pick`, rebase picks and `git rebase --continue` skip `commit-msg`: `post-commit` checks those commits against the locks without the suite, and `status` and `pr` name them; `git am` and `git rebase --apply` run no `post-commit`, so only `status` and `pr` name them (item 141) (*CI*).

## 10. Out of scope

- `review = "github"` (reserved).
- Fork PRs.
- Git hosts other than GitHub.
- Windows.
- Running the build on the hook's copy.
- Token limits for the review.
- Starting the RED or GREEN sessions, or detecting which agent wrote a commit: the session the user talks to starts them, `[roles] red` and `green` only record its choice (item 64). The lock is the mechanical guarantee.
- A separate intent file: the PR body is the intent.
- Shadow review, and running the review in parallel with CI.

## 11. Versioning

`shipcraft` follows semantic versioning. This contract is **2.105.0**. A change that breaks a config, a lock, a command or a refusal code raises the major version. The lock carries its own `format` version. A new lock format that a binary writes while still reading the previous one is a minor change, since no lock already written stops being valid (lock format 3, item 43, in 2.3.0). `shipcraft_min` lets a project require a minimum binary, and `init` writes the running binary's `major.minor`. Releases ship one archive per macOS target (`aarch64`, `x86_64`), each holding only the `shipcraft` binary, with a `SHA256SUMS` file. On other platforms, build from source with `cargo install --path nucleo`.
