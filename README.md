# Shipcraft

**Shipcraft is a command-line tool for projects where coding agents (Claude Code, Codex, Gemini) write the code. It stops the agent from making failing tests pass by changing the tests, and it puts a second agent's review in front of every merge.**

One agent, the RED, writes the failing tests, and Shipcraft locks them. The agent that writes the code, the GREEN, can't edit, skip or delete a locked test, or change the test config, to turn the suite green: the git hook refuses the commit, and `shipcraft ci` checks every commit again from a clean checkout. Before `shipcraft merge` lets a pull request in, CI has to pass and a different agent has to approve it. The review runs on the Codex, Claude or Gemini CLI you already have; without one, `init` turns the review off.

## What you get

- **Green tests you can trust.** When the suite passes, the code changed to meet the locked tests, not the other way around.
- **A second reader on every pull request.** A different agent reviews the change against your spec, and a blocker counts only if the reviewer reproduced it.
- **A merge gate.** `shipcraft merge` refuses until CI and the review are green; skipping the review takes a written reason, recorded in the PR, and CI can't be skipped.
- **Agents that recover on their own.** Every refusal says what happened, why, and the next step, usually the exact command.
- **Numbers that stay on your machine.** `shipcraft report` shows the time from locking the tests to merge, the refusals and how long the hook takes.

**Is it for you?** Yes, if coding agents write a real part of your code, your project has tests (pytest, vitest, jest, Go, or any runner that writes JUnit XML) and lives in git, and you work on macOS, or on Linux building from source. Not yet, if you're on Windows. Not useful if your project has no tests.

To install and run a first cycle, see [Quick start](#quick-start); for what it guarantees and what it doesn't, see [below](#what-it-guarantees-and-what-it-doesnt).

What a refusal looks like:

```text
$ git commit -m "fix rounding"
shipcraft refused: locked test tests/test_invoice.py changed after RED (index)
Why: RED is the contract: GREEN changes the code, not the test that judges it
Next: undo the change in tests/test_invoice.py; if the test looks wrong, stop and tell the RED author
```

In short, a seatbelt for test-driven development with coding agents. Code is cheap now. Judgment isn't. Shipcraft makes sure the judgment you put into a test can't be quietly undone by the code that is supposed to satisfy it, and it stays out of the way the rest of the time.

---

## Why

A coding agent asked to make a failing test pass has two ways to do it: fix the code, or "fix" the test. Most of the time it fixes the code. Sometimes, under pressure from a hard bug, a confusing assertion or a long session, it edits the assertion, skips the case, deletes the file, or changes the runner config so the suite goes green. Every one of those looks like progress in the diff summary.

Prose rules in `AGENTS.md` ("never edit the tests") help, but nothing enforces them. Shipcraft turns that rule into a mechanical check that runs where agents can't argue with it: in the git hook and again in CI.

## What it catches

| The problem | What Shipcraft does |
|---|---|
| An agent edits, skips or deletes a failing test, or changes the test config, so the suite goes green | The git hook refuses the commit, in three lines: what happened, why, and the next step |
| Someone skips the hook (`git commit --no-verify`, an edited hook) | `shipcraft ci` re-checks every commit of the branch from a clean checkout; the full suite runs in CI too, on your machine or in your GitHub checks ([docs/github-ci.md](docs/github-ci.md)), except on docs-only PRs |
| A PR changes the config to switch off its own checks | The PR is judged by the config on the base branch, not by its own |
| The code that passes the tests was never read by anyone else | A different agent (Codex, Claude or Gemini) reviews the PR against your spec; a blocker counts only if it reproduced it |
| A merge goes in before CI and review are green | `shipcraft merge` refuses; `--no-review "<reason>"` waives the review, never CI, and the reason is recorded in the PR and in the numbers |
| Agents that don't know the process | `init` writes the cycle into `AGENTS.md`, and every refusal names the next step, often the exact command |
| No way to tell whether the process pays for itself | Every hook, CI and review run is logged on your machine; `shipcraft report` gives the times and refusals |

## How it works

Work is split into two roles, and they should be different agents (or an agent and you):

- **RED** writes the tests that describe the change and runs `shipcraft red`. Shipcraft runs the suite, requires it to **fail on assertions**, and writes a **lock** with a hash of every test file, the config and the failing cases. The lock is committed with the tests.
- **GREEN** writes the code. While the lock is open, any commit that changes, deletes or skips a locked test, or touches the config, is refused. The first commit where every locked case passes **closes the lock by itself**.

```mermaid
flowchart LR
    A[RED writes tests] --> B["shipcraft red<br/>suite must fail"]
    B --> C[lock committed: open]
    C --> D[GREEN writes code]
    D --> E{git commit}
    E -- locked test changed --> F[refused, 3 lines]
    F --> D
    E -- locked cases still red --> D
    E -- all locked cases pass --> G[lock closes in a commit right after]
    G --> H["shipcraft pr<br/>CI + review"]
    H --> I["shipcraft merge"]
```

The hook only runs the locked cases, so commits stay fast. `shipcraft ci` then repeats every check on every commit of the branch, from a clean checkout, and the full suite runs in CI, on your machine or in your GitHub checks (docs-only PRs skip it). A commit made with `--no-verify` or with an edited hook is caught there.

Every refusal is three lines: **what happened, why it matters, and the next step**. Most "Next" lines contain the exact command to run, so an agent that has never heard of Shipcraft can recover on its own.

## What it guarantees, and what it doesn't

**It guarantees** that a branch cannot reach your main through `shipcraft merge` (or through required status checks on GitHub) if any commit changed, removed or skipped a test that was locked at RED, or changed the config that decides how tests run, while the lock was open.

**The threat model is the honest agent that makes mistakes or takes shortcuts.** It is not an adversary rewriting Shipcraft itself. Shipcraft does not sandbox anything, and a determined human with admin rights can always merge around it. When that happens, `shipcraft ci` on main reports the merges that skipped the gate.

**It does not judge whether your tests are good.** That's the RED's job, and the review layer's. Shipcraft protects the judgment once it has been made.

## Quick start

What you need:

- **macOS** (Apple silicon or Intel) for the npm package and `install.sh`. On Linux, build from source (below). Windows is not supported.
- **git**, and a project with tests: Python with pytest, TypeScript/JavaScript with vitest or jest, Go with [gotestsum](https://github.com/gotestyourself/gotestsum) (`go install gotest.tools/gotestsum@latest`), or any runner that writes JUnit XML (see [Configuration](#configuration)).
- Optional, for `shipcraft pr` and `shipcraft merge`: a GitHub remote named `origin` and `gh` logged in; for `shipcraft pr`, also write access to `origin` for the `gh` account, which `pr` checks before it pushes anything. Without a remote, the work stays local and `shipcraft ci --base <base>` is its finish line.
- Optional, for the review: the `codex`, `claude` or `gemini` CLI. The review sends the diff to that agent's provider; without one, `init` turns the review off.

Installing is two steps, and step 2 is required: add the package (or the binary), then run `init` at the repository root. `init` sets up Shipcraft and wires its hooks; until it runs, Shipcraft checks none of your commits. From the npm package, step 2 is `pnpm exec shipcraft init`, or `npx -- shipcraft init` with npm, yarn or bun (the hooks run this install from `node_modules/.bin`, so Yarn Plug'n'Play is not supported).

```bash
# A Node/TypeScript project (macOS): pin Shipcraft in the project, like any dev dependency
pnpm add -D shipcraft          # step 1, or: npm i -D shipcraft, yarn add -D shipcraft (yarn 1 at a workspaces root: yarn add -D -W shipcraft), bun add -d shipcraft
pnpm exec shipcraft init       # step 2 (required), or: npx -- shipcraft init; the hooks call this project's install

# macOS (Apple silicon or Intel), any language: the latest release, checksum-verified, into ~/.local/bin
gh repo clone victorassisalves/shipcraft && bash shipcraft/install.sh

# or build from source (macOS or Linux, Rust toolchain)
git clone https://github.com/victorassisalves/shipcraft && cd shipcraft
cargo install --path nucleo
```

`install.sh --version <v>` pins a version and `install.sh --uninstall` removes the binary. It needs `gh` logged in. With the npm install, `shipcraft` is not on your `PATH`: run it through the project (`pnpm exec shipcraft …` or `npx -- shipcraft …`).

With `install.sh` or `cargo install`, step 2 is, in your project (`install.sh` puts the binary in `~/.local/bin`; if that folder is not on your `PATH`, run `export PATH="$HOME/.local/bin:$PATH"` first, or add it to your shell profile):

```bash
shipcraft init          # detects the language, writes .shipcraft.toml, wires the hook
```

Either way, `init` ends with the files to commit (`shipcraft: ready. Commit …`, or, when a suite it tried runs no test, `shipcraft: not ready` and the suites to fix first): `.shipcraft.toml`, `.shipcraft/`, and the hook manager's file and `AGENTS.md`/`CLAUDE.md` when it wrote them. Commit all of them, plus `package.json` and its lockfile with the npm install:

```bash
git add .shipcraft.toml .shipcraft    # plus every other file init listed (AGENTS.md, CLAUDE.md, the hook manager's file),
                                      # and package.json with its lockfile (pnpm-lock.yaml, package-lock.json, yarn.lock or bun.lock)
git commit -m "add shipcraft"
```

Git does not commit hooks: every other clone installs the dependencies and runs `init` once (or the hook manager's install). Until then nothing runs at its commits, and CI is the backstop.

A cycle (with the npm install, run each `shipcraft` command through the project's install, from the repository root: `pnpm exec shipcraft red` or `npx -- shipcraft red`; `git` stays as is):

```bash
# work on a branch: `shipcraft pr` refuses the default branch
git switch -c invoice-rounding

# RED: write the failing tests, then lock them
shipcraft red
git add -A && git commit -m "red: invoice rounding"

# GREEN: write the code; commit as often as you like
git commit -am "fix rounding"      # the lock closes on the first fully green commit

# open the PR (needs a GitHub remote named origin and gh logged in): CI runs, then the review
# when an agent is configured (init turns review off if it finds no codex, claude or gemini),
# and their statuses are published
shipcraft pr --title "Invoice rounding"

# merge only when CI is green and the review approved (or is off)
shipcraft merge 42
```

`shipcraft status` shows the open locks and how protected the repository really is.

Without a GitHub remote, the cycle still works up to the commits: `red`, the hook and `shipcraft ci --base <ref>` run locally; `pr` and `merge` need GitHub.

### See it refuse

After the RED commit, before you write the code, try the four shortcuts an agent takes. Make each change, run `git commit -am "fix rounding"`, read the refusal, and undo it with `git restore --staged --worktree <file>` before the next one:

1. change the expected value in a locked test: `shipcraft refused: locked test <file> changed after RED`;
2. skip the test (`t.Skip`, `pytest.mark.skip`, `it.skip`): the same refusal;
3. delete the test file: `shipcraft refused: locked file <file> was deleted`;
4. change `.shipcraft.toml`: `shipcraft refused: .shipcraft.toml changed … with lock … open`.

Each refusal goes on with a `Why:` line and a `Next:` line that says how to recover.

### Contributing to a project that doesn't use Shipcraft

Work as usual on your branch: `init`, RED, GREEN, `shipcraft ci --base <base>`. The setup, the locks and the closing commits stay on that branch, which keeps the guarantee and its history. When the lock is closed, `shipcraft export --base <base> <branch>` writes `<branch>`: the same commits on the same base, without `.shipcraft.toml`, `.shipcraft/`, the hook manager files and Shipcraft's block in `AGENTS.md` and `CLAUDE.md`, and without the commits that change only them. Your own changes to `AGENTS.md` and `CLAUDE.md` stay. It lists what it left out; a change of yours to the other files has to be added by hand. Push `<branch>` to your fork and open the PR from it; `shipcraft pr` is for projects that use Shipcraft.

### Removing Shipcraft

Run `shipcraft uninstall`, with no lock open. It removes Shipcraft's files and its parts of shared files, in the working tree and the hooks folder only: `.shipcraft.toml`, the briefs and locks in `.shipcraft/` (whatever their content, even a config or brief you wrote yourself), Shipcraft's block in `AGENTS.md` and `CLAUDE.md` (the rest of the file stays; a file left with nothing else is removed), its plain git hooks, its lines in `.husky/commit-msg`, `.husky/post-commit` and `.pre-commit-config.yaml`, and its commands in the lefthook file (the file itself stays). It copies everything it removes or changes to `.git/shipcraft/uninstalled/` first, leaves a Shipcraft block or hook line edited by hand and names it, and prints the commit to make; the locks stay in git history. It stops with nothing changed on a shape `init` does not create (a symbolic link, a hooks folder moved by hand) and prints the manual steps below. `shipcraft uninstall --dry-run` prints the same list and changes nothing. Then remove the binary: `pnpm remove shipcraft` (or `npm rm shipcraft`) with the npm install, `install.sh --uninstall` with the script, or `cargo uninstall shipcraft` from source.

By hand, for what `uninstall` leaves (anything edited by hand):

1. Delete `.shipcraft.toml` and the `.shipcraft/` folder.
2. Remove the block between `<!-- shipcraft -->` and `<!-- /shipcraft -->` in `AGENTS.md` and in `CLAUDE.md` (delete either file if `init` created it and nothing else is in it).
3. Remove the hooks: with plain git hooks, `commit-msg` and `post-commit` in the hooks folder (`git rev-parse --git-path hooks` prints it), the two files marked `# shipcraft hook`; with husky, the `shipcraft` lines in `.husky/commit-msg` and `.husky/post-commit`; with lefthook, the `shipcraft` command (its `shipcraft:` key and `run:` line) under `commit-msg` and under `post-commit`; with pre-commit or prek, the whole `- repo: local` item that holds `shipcraft-check` and `shipcraft-close`, not only its `shipcraft` lines.

Upgrading: with the npm install, `pnpm add -DE shipcraft@latest` (or `npm i -D --save-exact shipcraft@latest`) and commit `package.json` with the lockfile; every clone then gets the same version. To go back, pin the previous one exactly: `pnpm add -DE shipcraft@<version>`, and commit both files again. With `install.sh`, run it again, or `install.sh --version <version>`. A version older than the config's `shipcraft_min` refuses to run: going back past it also means lowering `shipcraft_min` in `.shipcraft.toml`, with no lock open. Release notes say which version to go back to when a release changes something you may want to undo.

## Commands

| Command | What it does |
|---|---|
| `shipcraft init [--lang python\|node\|go] [--github]` | Detects the language and test runner, writes `.shipcraft.toml`, and wires the hook into your hook manager. |
| `shipcraft --version` | Prints the version and build commit. |
| `shipcraft red` | Runs the suite, requires assertion failures, and writes the lock in `.shipcraft/locks/<id>.json`. |
| `shipcraft check [--commit-msg <file>]` | Called by the hook. Judges the commit being made against open locks and closes a lock when its cases pass. |
| `shipcraft close` | Closes a lock in its own commit; the post-commit hook runs it, and you can run it by hand. |
| `shipcraft ci --base <ref> [--pr]` | Re-checks every commit in `<ref>..HEAD` and runs the full suite on HEAD, unless the PR is docs only or `[execution] suite_checks` leaves the suite to your GitHub checks. Runs locally or in GitHub Actions. |
| `shipcraft export --base <ref> <branch>` | For a project that doesn't use Shipcraft: writes `<branch>` with your commits since `<ref>`, without Shipcraft's files (config, locks, briefs, Shipcraft's block in `AGENTS.md` and `CLAUDE.md`, hook manager files) and without the commits that change only them. Push it to your fork and open the PR from it. |
| `shipcraft pr [--title <t>] [--body <file>] [--merge]` | Pushes the branch, opens or updates the PR, runs CI and review, and publishes the `shipcraft/ci` and `shipcraft/review` statuses. With `--merge`, once the PR is ready it then merges it exactly as `shipcraft merge <n>`. |
| `shipcraft review [--pr <n>]` | Runs the review on the local HEAD (to catch blockers before opening the PR) or on any PR. |
| `shipcraft merge <pr> [--no-review "<reason>"]` | Merges only when CI and review are green on the PR's head. `--no-review "<reason>"` is the recorded way out, and the reason shows up in the PR and in the numbers. |
| `shipcraft status` | The open locks, and how protected the repository really is (branch protection or only `shipcraft merge`). |
| `shipcraft uninstall [--dry-run]` | Removes what `init` wrote from the working tree and the hooks folder, keeping a copy, and prints the commit to make. |

## Languages, runners and hook managers

| | Supported |
|---|---|
| Languages | Python, TypeScript/JavaScript, Go, and any runner that writes JUnit XML through a generic suite |
| Runners | pytest, vitest, jest, `go test` / gotestsum, anything else via `[[suite]]` |
| Hook managers | plain git hooks, lefthook, husky (9, 7 and 8), pre-commit and prek |
| Repositories | single package or monorepo (several `[[suite]]` entries), TypeScript project references (`[build]`) |
| CI | local (on your machine, no runner needed) or GitHub Actions |
| Review | a separate agent session: Codex, Claude or Gemini CLI |

When `init` finds a hook manager, it integrates with it instead of overwriting it. Shipcraft never edits your test files, your runner config or your existing hooks.

## Configuration

`shipcraft init` writes `.shipcraft.toml`. In `command`, `{junit}` is replaced by the path where the runner writes its JUnit report. A typical file:

```toml
shipcraft_min = "2.0"

[[suite]]
name = "api"
root = "packages/api"
command = "npx --no -- vitest run --reporter=junit --outputFile={junit}"
globs = ["**/*.test.ts", "vitest.config.*"]

[execution]
ci = "local"        # local | github | off
review = "local"    # local | off

[roles]
review = "codex"    # codex | claude | gemini
```

Two rules keep the config honest:

- **The config is part of the lock.** It can't change while a lock is open.
- **A PR is judged by the config on the base branch,** not by its own. A PR can't switch off its own review. When the base branch has no `.shipcraft.toml` yet (the PR that installs Shipcraft), there is nothing on the base to switch off, so another config judges the PR: `shipcraft ci` uses the one committed at the PR's HEAD, and `shipcraft pr` and `shipcraft merge` use the one in the working tree where they run. Each says so in one line.

**Adding a package with a new suite.** Once the base branch has a `.shipcraft.toml`, a `[[suite]]` added in the same PR as its first tests doesn't run in CI, and `shipcraft ci` refuses its locked cases as missing. Bring the suite first, in a PR of its own: the package, its `[[suite]]` entry and one passing test. Once that's merged, rebase and write the RED. `shipcraft red` warns when changed test files match no suite's globs, or when the lock has cases in a suite the base doesn't have.

A layer that is switched off is labeled "off in .shipcraft.toml" on every PR, so nobody mistakes it for a check that ran.

## The layers

| Layer | When it runs | What it catches |
|---|---|---|
| Hook | every commit | edits to locked tests or config, skipped or missing cases; closes the lock when green |
| CI | every PR | everything the hook checks, on every commit, from a clean checkout, plus the full suite |
| Review | every PR, after CI is green | a different agent reads the diff against the spec and the PR body, and runs its own checks. A blocker counts only if the reviewer reproduced it and it breaks a quoted spec rule or crashes. Errors, timeouts and quota failures are never an approval. |
| Merge gate | `shipcraft merge` | refuses unless CI and review are green on the PR head |

A PR that changes only docs (a `*.md` at the root, or anything under `docs/`) still gets every commit checked, but skips the build and the suites, so specs and docs reach main in seconds. Any doubt, such as a Markdown file a suite reads as a test, runs everything.

On a public repository (or a paid GitHub plan), `shipcraft init --github` also marks both statuses as required, so the platform enforces the gate too.

## Measured, not asserted

Shipcraft records every hook, CI and review run in `.git/shipcraft/runs.jsonl`: layer, result, refusal code and time. Nothing is sent anywhere. `shipcraft pr` puts the branch's numbers in the PR summary. `shipcraft report` reads the same log and gives, per lock, the times from RED to close and to merge, with daily runs, refusals and hook times (`--json` for scripts).

Every rule in Shipcraft has to pay for itself. It ships with the metric that justifies it and the condition that removes it. Rules that don't catch anything in practice get deleted.

## Working with coding agents

Agents don't need a plugin, an MCP server or a skill. They find Shipcraft the same way they find every other project constraint:

- `git commit` runs the hook, and refusals say exactly what to do next;
- `shipcraft init` writes a short block in `AGENTS.md` that tells agents the cycle: write the failing test and stub, run `shipcraft red`, commit the tests with the lock, then implement. In our trials (four runs per arm, a small sample) the earlier block took agents from 0/4 to 4/4 running `shipcraft red` before the first commit.
- Since 2.17, the block also asks for the RED and the GREEN in separate sessions (a subagent per phase in Claude Code, a new `codex exec` per phase in Codex), and `init` adds an import of it to `CLAUDE.md` when Claude Code is installed or the file exists, since Claude Code reads `CLAUDE.md`. `init` upgrades a block it wrote earlier and keeps one you edited; while `AGENTS.md` holds an edited or older block, `CLAUDE.md` is left alone and `init` says so.
- `shipcraft --version` and `shipcraft --help` say when the repository has no `.shipcraft.toml` yet: one line names `init` as the required next step, with the one command to run (`pnpm exec shipcraft init`, `npx -- shipcraft init` or `shipcraft init`, by how Shipcraft is installed).

Give the RED and the GREEN to different sessions. They can be the same model; separate context is what matters.

For how to run the cycle well (specs, spec review, item size, repairing a wrong locked test, review findings), see [docs/guide.md](docs/guide.md).

## Status and limits

Shipcraft 2 is a rewrite of an earlier internal version, built and measured in public from here on.

- **Binaries:** prebuilt for macOS (Apple silicon and Intel) through `install.sh`; on Linux, build from source with `cargo install --path nucleo`.
- **Windows:** not supported.
- **Fork PRs** are refused by the local review. The good-faith model doesn't hold for code from outside.
- **Not yet:** a hosted review layer (`review = "github"`), and other CI providers.

## Development

```bash
cargo build --release --manifest-path nucleo/Cargo.toml -j 4
bash acceptance/run.sh nucleo/target/release/shipcraft all   # the full acceptance battery
```

Shipcraft is developed with Shipcraft: specs in `docs/`, RED and GREEN by separate agents, and every change gated by the battery and a review.

## Contributing

Pull requests from outside the project are not accepted for now; bug reports and field reports are welcome as issues. Tried it? A field report helps most: where you got stuck in this README, how long the hook took, and any refusal that looked wrong, with its three lines. See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for vulnerabilities.

## License

[Apache License 2.0](LICENSE)
