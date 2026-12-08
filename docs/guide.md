# Using Shipcraft well

The [README](../README.md) shows how the lock works. This page explains how to run the cycle so the review approves on the first round more often. These are recommendations, not checks: nothing here is enforced unless the text says a command does it. They come from developing Shipcraft with Shipcraft and from the projects that use it.

The short version:

1. One behavior per item, written down as a spec before any test.
2. Have a different agent review the spec before the RED.
3. Keep the change small enough to review: split it before the RED, not after.
4. RED, GREEN and review each run in their own session. The reviewer should not be the agent that wrote the code.
5. When a locked test is wrong, repair it with a new RED. The GREEN never repairs it.
6. Read the numbers in `shipcraft report` and keep only the rules that pay off.

## 1. Choose the roles once

Write down in `.shipcraft.toml` who does what, so the choice lives in the repository and not in someone's memory. A PR is judged by the config on its base branch, and the config can't change while a lock is open, so commit config changes like this one on their own, with no lock open, and merge them before the items that rely on them.

```toml
shipcraft_min = "2.20"

[roles]
red = { agent = "codex", effort = "medium" }
green = "claude"
review = { agent = "codex", effort = "medium" }
```

- **Shipcraft runs only the reviewer.** `red` and `green` are shown by `shipcraft status` and in the line `red` prints after it locks, so the session that starts each phase knows which agent to use. Shipcraft does not check who wrote a commit; the lock is the guarantee.
- **Separate context matters more than separate models.** The RED and the GREEN can be the same model, but they must be different sessions. The GREEN starts from the spec and the locked tests, not from the RED's reasoning.
- **Pick a reviewer that did not write the code.** A reviewer from another model family is less likely to share the author's blind spots. At the very least, use a fresh session.

## 2. Write a spec per item

The reviewer judges the change against the spec, and the RED writes its tests from it. A vague spec gives you tests that lock the wrong thing and reviews that keep finding new cases. One file per item works well, for example `docs/spec/item-<n>.md`.

A good item spec has:

- **One behavior,** stated as what the user sees: inputs, outputs, messages, exit codes, files written. If you need "and also", it is probably two items.
- **The inputs it reads, and their shapes.** For every file, format, flag, environment variable or tool output the change reads, say which reader or grammar applies, which variants are accepted (empty, missing, very large, other encodings, symbolic links, Windows line endings), and what happens when reading fails. In Shipcraft's own development, inputs the spec left open were a frequent reason a review blocked.
- **The current behavior it keeps.** List what today's code does on the paths the change touches, and mark each point *keep* or *change*. Without that list, the RED tends to forbid something the code already does on purpose.
- **The earlier behaviors it touches.** Name the earlier items or tests that cover the same paths, so the RED reads them first and does not contradict them.
- **Known limits.** Write down what the item deliberately does not handle. Shipcraft's review treats a defect the spec names as a known limit as a note, not a blocker, so you don't get the same argument round after round.

Give the spec to the reviewer: `[review] spec` for one project-wide file, and `[review] spec_files` (globs) so every spec file the change touches goes to the reviewer:

```toml
shipcraft_min = "2.97"   # spec_files needs 2.97 or later

[review]
spec_files = ["docs/spec/*.md"]
```

## 3. Review the spec before the RED

A problem found in the spec costs a few minutes. The same problem found in the PR review costs a round: a RED repair, a GREEN fix, CI and the review again.

Shipcraft has no command for this step yet. Run it by hand: start a session of an agent other than the spec's author, give it the spec and read access to the code, and ask it to change nothing. A short brief that works:

```text
You are reviewing a SPEC before any test or code is written for it.
Read docs/spec/item-<n>.md, the earlier specs it names, and the code it touches.
Do not modify anything.
List what the spec leaves open or gets wrong, as seen by someone who must implement it.
For each finding: the sentence of the spec, a concrete scenario where a reasonable
implementation would go wrong, and the consequence (wrong result, extra cost, unclear contract).
First: which inputs does the item read without saying which reader applies,
or what happens when reading them fails?
```

This step is practice from our own development, not yet measured on its own: try it, and watch your review rounds (section 10). Fix the spec, then run it once more. Stop after two rounds: a finding that still matters after that is usually a decision for you, not a gap the reviewer can close. Finding edge cases is the RED's job; the spec review catches contradictions and open readings.

## 4. Keep the change reviewable

Big PRs take more review rounds, and each round costs more. `shipcraft pr` writes a size line in the PR body and suggests a split above `[pr] warn_lines` product lines (`500` by default; tests, locks and generated files don't count). `shipcraft report` shows how your merged PRs did by size, and suggests a limit once there is enough data.

Split before the RED, when splitting is still cheap: two items with their own specs and locks. A split after the review started means redoing the RED.

Size isn't the whole story, though. Small PRs also take several rounds when the spec left an input or an edge open. That's what sections 2 and 3 are for.

## 5. The RED

- **Start it from the spec, in a new session.** The `AGENTS.md` block that `init` writes tells the agent the cycle: failing tests and stubs, `shipcraft red`, commit the tests with the lock.
- **One locked case per rule in the spec,** plus the edges the spec names. A good case fails on a plausible wrong implementation, not only on a missing one.
- **Lock behavior, not wording you don't care about.** A test that pins an incidental message or an order the spec doesn't promise is a wrong locked case waiting to happen.

## 6. The GREEN

- **A new session, with the spec and the locked tests.** It does not need the RED's conversation.
- **It changes code, never the locked tests or the config.** The hook refuses that anyway. Every refusal names the next step, so let the agent read and follow it.
- **The lock closes by itself** on the first commit where every locked case passes. `shipcraft status` says whether it closed.

## 7. When a locked test is wrong

Sometimes the RED locked a case that contradicts the spec, or that no correct implementation can pass. Don't let the GREEN work around it.

- **Before any GREEN commit:** `shipcraft red --replace --reason "<why>"` (2.95 or later) closes the open lock as abandoned and takes a new RED on the same branch. Use it when the cases or the stubs' signatures must change shape.
- **After the GREEN started:** start a new RED session that has not seen the GREEN's code, give it the spec and the wrong case, and have it fix the test. Then run `shipcraft red --redo`, which rewrites the open lock in a commit of its own. A redo cannot drop or rename a case (`redo-drops-case`), and it still needs the locked cases to fail (`red-already-passes`), so run it on the RED's code: if GREEN commits already pass the fixed case, set them aside and put them back after the redo commit.
- **If the spec was wrong,** fix the spec first, in its own commit, then repair the test.

## 8. The PR and the review

- **Run `shipcraft review` before opening the PR** to catch blockers on your machine; `shipcraft pr` runs CI and the review and publishes both statuses.
- **A blocker has to be reproduced.** The reviewer blocks only on a defect it reproduced, that breaks the spec or crashes on valid input, and that a user can reach. Anything else is a note.
- **Fix review findings like any change:** a missing case goes back through a RED (a new lock), and the GREEN fixes the code.
- **Look for repeated classes.** `shipcraft report --findings` lists the Blocking findings of merged PRs, grouped by class. Add your project's own classes with `[[findings.class]]`. When one class keeps coming back, write its invariants in a short file and give it to the reviewer with `[review] guide` (2.52 or later), and name it in the next specs that touch it.

## 9. Skipping the review

`shipcraft merge <pr> --no-review "<reason>"` merges without the review, never without CI. The reason goes into the PR and into the numbers. Use it for changes where a review adds nothing (a dependency bump your CI covers, a revert), not to get past a review you disagree with: answer the finding in the spec instead, or mark it as a known limit.

## 10. Measure

`shipcraft report` reads the local run log: time from RED to merge, review rounds and change requests per PR, refusals, and hook times. Look at the PRs that took 3 rounds or more, not only at the average. Before you add a rule of your own, write the number that would justify it and the one that would make you drop it, then check them after 10 or 20 items.
