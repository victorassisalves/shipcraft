# A phase ends with a result a program can read, and a handoff (item 160)

Issue 192. Status: written, before its spec review; the command table, the refusals table and section 11 of `docs/spec.md` take this item's rows when the review closes.

Today a phase ends in prose. The GREEN "reports a wrong test with the reason" (item 68), and a session that could not finish says so in its own words, or says nothing. A program that starts the phases cannot tell "wrong test" from "could not do it" without a model reading the text, and a session can end with no fact in git at all (adversarial review of the orchestrator plan, 2026-12-04, risks R4 and R5). The next phase also starts from the previous one's chat text, which a new session does not have.

`shipcraft phase` records how a phase ended, in one file per phase, with a short handoff for the next phase. The block and the briefs tell each phase to end with it. Nothing else decides differently because of it: the hook, CI, `red`, the lock and `merge` do not read it.

**A feature, version 2.96.0.** A new command, one new `status` line, one new line in the block and one in each brief. No lock, config key, refusal or exit code that exists today changes.

**Current behavior** on these paths (keep unless marked change):
- The block `init` writes (item 159's) and the RED and GREEN briefs (item 145's). Change: one line each (point 3); the earlier block becomes a known block, as in items 145 and 159.
- `status`: its lines, their order, its exit code and its one `gh` call. Change: one line added (point 2), nothing else.
- `.git/shipcraft/`: `runs.jsonl` and `tmp` live there (`git rev-parse --git-path`), created when absent. Keep; the new folder `phase/` sits beside them and is never versioned.
- The wrong-test repair (item 68: stash, a new RED with `red --redo`, or `red --replace` under item 159). Keep, byte for byte; point 3 only adds what the phase writes before it stops.
- `red`, `check`, `close`, `ci`, `pr`, `merge`, `report`, `export`, `uninstall`: keep, untouched. `uninstall` does not remove `.git/shipcraft/` today and still does not.

**1. `shipcraft phase`.** `shipcraft phase <red|green> --result <ok|wrong-test|blocked>`, with `--reason <text>` (required for `wrong-test` and `blocked`, refused with `ok`), `--test <case id>` (one or more, required for `wrong-test`, refused otherwise), `--interface <text>` (optional, `wrong-test` only: the interface the phase proposes instead) and `--handoff <file>` (required; `-` reads stdin). Each option once, except `--test`; any other combination is the usage error (exit 2, no file written). `--reason` and `--interface` follow item 159's `--reason` grammar (one line, not empty after trimming, at most 300 bytes).
- **The handoff** is UTF-8 text of 1 to 20 lines with exactly these three headings, each once, in this order, each followed by at least one non-empty line: `Done:`, `Locked:`, `Next needs:`. Anything else refuses `phase-handoff-invalid`, naming the first problem.
- **`ok` needs its fact in git.** For `red`: HEAD holds exactly one open lock and the working tree has no change to a file that lock protects. For `green`: no lock is open at HEAD, and a lock was closed on this branch since the base. Otherwise `phase-ok-without-fact` (Why names the missing fact; Next: commit the phase's work, or end it with `--result blocked`).
- **`wrong-test`** is the GREEN's only: `phase red --result wrong-test` is the usage error. Every `--test` must be a case of HEAD's open lock; otherwise `phase-unknown-test`, naming the first one.
- **The file.** `<git path shipcraft/phase>/<red|green>.json`, written through a temporary file renamed into place, replacing an earlier result of the same phase. Exactly these keys in this order: `format` (1), `phase`, `result` (`ok`, `wrong_test`, `blocked`), `head` (HEAD's commit id, 40 hex), `lock` (the open or just-closed lock's id, or `""`), `tests` (array, empty unless `wrong_test`), `reason`, `interface` (each `""` when not given), `handoff` (the text, LF line endings), `at` (the time, RFC 3339 with offset). A write that fails refuses `phase-write-failed` and leaves the earlier file's bytes.
- **Output.** One line: `shipcraft: phase <phase> ended <result>, recorded in <path>`. Exit 0. No run-log row (the result is not a measured layer).

**2. `status` shows the last result.** After the `open locks` line, one line per result file that exists and parses, `red` before `green`: `shipcraft: phase <phase>: <result> at <12 hex of head>` followed by ` (stale: HEAD moved)` when `head` is not HEAD or one of its first-parent ancestors since the base. A file that does not parse prints `shipcraft: phase <phase>: result file unreadable`. No file, no line. `status`'s exit code does not change.

**3. The block and the briefs.**
- The block gains one line right after the line that starts `- A session told it is the RED or the GREEN does that phase only`: ``- Each phase ends by running `shipcraft phase <red|green> --result <ok|wrong-test|blocked> --handoff <file>` (the handoff: `Done:`, `Locked:`, `Next needs:`, at most 20 lines), and the session the user talks to reads the result from `shipcraft status` and gives the handoff to the next phase's prompt. A phase that ends with no result and no commit is a failed attempt: set its leftover work aside as in the repair above before starting it again.``
- `red.md` and `green.md` each gain, as their last rule, the matching line: end with `shipcraft phase red ...` / `shipcraft phase green ...`; the GREEN's names `--result wrong-test --test <id> --reason <why>` as how a wrong test is reported.
- Forms, known blocks and existing installs follow items 61, 68, 145 and 150: the command is written in the project's invocation; item 159's block becomes a known block; nothing migrates outside `init`.

**Known limits.**
- The result is the phase's own word, except `ok`, which is checked against git. A phase can still end `blocked` when it should not have.
- The file is local to the clone (or the worktree's git folder): a phase run on another machine leaves no result here.
- Nothing times a phase: "no result after a maximum time" is the rule of whoever starts the phases, and the block's line says what to do then.
- The handoff's content is not judged, only its shape.

**Touches.** The RED reads these first.
- **Assertions that change (the current block and the brief bodies, nothing else in them):** the files that pin item 159's block as the current one (`acceptance/lib/item61.sh`, `item68.sh`, `item85.sh`, `item86.sh`, `item89.sh`, `item145.sh`, `item150.sh`) and the files that pin the current brief bodies (`item70.sh`, `item74.sh`, `item75.sh`, `item84.sh`); the usage text's pins (items 110, 121 and 159's cases that read it); the version cases that read section 11.
- **Must keep passing unchanged:** every `status` case of items 5, 20, 25, 58, 62, 64, 73, 89, 101, 128, 134, 136 and 141 (no result file exists in them, so no new line); item 46's and item 159's repair cases; item 80's brief guard; item 135's and item 143's `export` and `uninstall` cases; items 116 to 119's structural caps.
- To do in the spec review: run every case of those files against a binary with points 1 to 3 and replace this list with the exact case ids, as item 145 did.

**Estimate:** about 36 new cases in `acceptance/lib/item160.sh`: point 1, 22 (each result for each phase, each refusal, the handoff's shape and its boundaries at 0, 20 and 21 lines, a missing heading, stdin, the replaced file, a failed write, the worktree's git path); point 2, 6 (no file, each result, stale, unreadable); point 3, 5 (block and briefs in each form, the upgrade from item 159's block); 3 controls (`status` with no file byte for byte, the repair lines unchanged).

**Measure and revert.** Metric: over the next 5 items, the share of phase endings a person has to classify (today: every one that is not a commit). Keep at 1 in 5 or fewer. Revert: a release drops the command, the `status` line and the three lines; the block joins the known blocks so `init` upgrades it back.
