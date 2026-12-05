# `status` reads the hooks under `core.hooksPath` (item 101)

Found on Hands-off on 2026-11-09 (POC-044, finding 4). The project keeps its hooks in `scripts/hooks` (`core.hooksPath = scripts/hooks`). Its `commit-msg` runs `exec "$HOME/.local/shipcraft-2/bin/shipcraft" check --commit-msg "$1"`, and its `post-commit` runs `exec "$HOME/.local/shipcraft-2/bin/shipcraft" close`. Git runs both, and every RED commit was checked. Yet `shipcraft status` printed `shipcraft: missing hook: the commit does not go through `shipcraft check`; run `shipcraft init``. `init` refuses any `core.hooksPath` other than `.git/hooks` (item 15a), so the advice cannot be followed. Every agent that read `status` saw it, and one following it would change the project's hooks. Victor's decision (2026-11-09): "Sim, próximo item".

1. **When this applies.** `git config core.hooksPath` is set (exit 0), and all of these hold:
   - its raw value is not exactly `.git/hooks`;
   - it is not a husky path (item 25's `init_tool::husky_path`);
   - item 25's `init_tool::present` is false;
   - no lefthook file (`LEFTHOOK_FILES`) exists.

   Every other case keeps today's route and text: unset, `.git/hooks`, husky, pre-commit or lefthook.
2. **What `status` prints then.** It reads the two hook files git runs, `git rev-parse --git-path hooks/commit-msg` and `hooks/post-commit` (`Repo::hook_path`, which honours `core.hooksPath` and worktrees), following symlinks.
   - **Reading a hook.** The file is read as bytes and split on `\n`. A trailing `\r` is stripped from each line. Bytes that are not UTF-8 are compared as bytes, so a Latin-1 comment does not hide a call line. A file that exists but cannot be read (permission, I/O) counts as `missing or not executable`.
   - A hook **calls shipcraft** when it is a readable, executable regular file holding a *call line*. Executable means any execute bit set, after following symlinks, as the own-hook route reads it today. A call line, after leading spaces and tabs and an optional `exec` followed by spaces or tabs, starts with a command word and is followed by spaces or tabs and the arguments:
     - `check --commit-msg` in `commit-msg`;
     - `close` in `post-commit`.

     After the arguments comes the end of the line, or a space or tab. The command word is one shell word: consecutive segments, each either unquoted text (no space, tab or quote) or text in double or single quotes (no escapes; an unclosed quote is not a call), ending at the first unquoted space or tab. Its value is the segments joined without their quotes, and its last `/`-separated component must be exactly `shipcraft`. So `"$HOME"/bin/shipcraft close` calls shipcraft (value `$HOME/bin/shipcraft`). Lines whose first non-blank character is `#` are skipped. Nothing is expanded or run. Examples that call shipcraft:
     - `exec "$HOME/.local/shipcraft-2/bin/shipcraft" check --commit-msg "$1"`;
     - `shipcraft close`;
     - `	/usr/local/bin/shipcraft close`.

     Examples that do not: `# shipcraft close`, `echo shipcraft close`, `shipcraft-old close`, `shipcraft closed`.
   - **Both call shipcraft:** one line `shipcraft: hooks in core.hooksPath <dir> call shipcraft (commit-msg and post-commit)`, where `<dir>` is the raw value (lossy UTF-8, as `init`'s refusal prints it). In the problems below, `<dir>/<hook>` drops one trailing `/` from `<dir>` before joining. An empty value is printed empty.
   - **Otherwise:** one line `shipcraft: missing hook: <problems>; add the shipcraft calls there (shipcraft init does not write under core.hooksPath)`. `<problems>` holds, joined by `, `, in this order, each that applies:
     - `<dir>/commit-msg is missing or not executable`;
     - `<dir>/commit-msg does not call shipcraft check --commit-msg`;
     - `<dir>/post-commit is missing or not executable`;
     - `<dir>/post-commit does not call shipcraft close`.

     For each hook, only one of its two problems is listed: the first that applies.
   - **Git failures.** If `git config core.hooksPath` fails (an exit other than 0 or 1), point 1 does not apply and today's route and line stay. Once point 1 applies, a failing `git rev-parse --git-path` for either hook prints `shipcraft: missing hook: could not read the hooks under core.hooksPath <dir>` instead of the problems list. `status` still exits as today.
3. **Current behavior** (rule 14):
   - The `status` hook line with `core.hooksPath` outside `.git/hooks` and no husky, pre-commit or lefthook: change, as points 1 and 2 say.
   - Every other `status` line, its order, exit codes, and the husky, lefthook, pre-commit and own-hook routes: keep.
   - `init` and its refusal on `core.hooksPath` (item 15a): keep. Its wrong `Next:` line is a separate item.
   - `status` writes nothing and runs no hook: keep.
4. **Touches.**
   - **Must keep passing unchanged:**
     - item 15a's `core.hooksPath` refusal cases;
     - item 25's husky and pre-commit status cases;
     - item 20.3's lefthook status cases;
     - item 58's status cases;
     - item 89's AGENTS.md status line;
     - item 70's status cases `v1-70.status-config`, `status-folder`, `status-format` and `status-malformed`: exit codes, line order, unchanged files, no project command run and no run-log write.

     The RED searches `acceptance/` for `status` cases whose fixture sets `core.hooksPath` to another directory and lists any whose hook line changes.
   - **The version:** 2.51.0 in §11, and `v1-87.version` with the version cases item 69 lists.
   - **New cases**, about 15:
     - Hands-off's real hook text, both hooks: the hooks line;
     - the hook that is missing, not executable, a symlink to an executable, and a directory;
     - each non-call example above;
     - single quotes, no `exec`, and a tab indent;
     - the order of several problems;
     - a worktree of the same repository: the same line;
     - the husky, lefthook and unset routes unchanged (controls).
5. **Measure and revert.**
   - **Metric:** on Hands-off with this release, `shipcraft status` prints the hooks line, and no agent there runs `shipcraft init` because of `status`.
   - **Revert:** a release that goes back to the one `missing hook` line.
6. **Known limits.** The check is textual: a hook that calls shipcraft through a wrapper script or a shell function reads as `does not call`. A hook that has the call line but exits before it reads as calling.
