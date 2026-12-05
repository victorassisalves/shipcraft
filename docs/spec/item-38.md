# Measuring the flow (item 38)

Time to main is Shipcraft's main number. It must come from what Shipcraft recorded, not from agents or prose, and not from git history: squash, rebase, fast-forward, deleted or reused branches and two locks on one branch each break a reconstruction from history.

1. **One event per step, recorded when it happens.** Besides today's rows, `red` (a lock written, or a refusal) and `close` (the commit that closes a lock exists: post-commit, or `shipcraft close`; never a pre-commit a later hook may abort) write a row. Every row carries `lock` (the lock id, or empty). `pr`, `merge`, and the `ci` and `review` rows run for a PR carry `locks`: the locks whose files changed between the PR's base and head, read from the PR's own diff (the files `shipcraft merge` already reads). The lock id is the item's identity: no branch name, author time or ancestry is read. A `hook` row with no open lock counts only in the hook totals. Recording is best effort: a failed append changes no exit code; the step it lost shows as not observed.
2. **`shipcraft report` reads only the run log** (no git history, no network, no agent) and prints one row per lock:
   - the times of `red`, `close` and `merge`, and the durations RED to close, close to merge, and RED to merge. A step's time is that of its first `passed` row; refusals and errors are counted but never set a time. A `merge` counts only when its base is the default branch. A lock whose `merge` passed is merged even with earlier steps missing: those durations are empty and the row says the steps were not observed here. A lock not yet merged is marked open; elapsed times are never filled in;
   - the reviews by result and whether the first one approved. A review that ended in `error` (timeout, quota) is counted apart and is not the first review; a reused verdict is recorded with `reused: true` and is not a new round;
   - the waiting: from the last `ci` that passed for the lock to its `merge`;
   - the hook and `ci` count, p50 and p90, and refusals by code.

   Then one summary per UTC day of the `merge` row: merged locks, the medians of RED to merge and of waiting, and the share approved on the first review.
3. **`shipcraft report --json`** prints one JSON object per line with a `kind`: first `meta` (the time of the first and last row, `null` with none), then `lock`, `day`, and `gap` (a line of the log that does not read, with its line number; the rest goes on). Empty values are `null`.

**Readings fixed after the RED (2026-10-26):**
- *Fields.* The `merge` row carries `base` and `default_branch` (branch names); it counts only when they are equal. Times are Unix seconds and durations are seconds. `--json` uses: `meta` with `first_at`, `last_at`; `lock` with `lock`, `state` (`open` or `merged`), `red_at`, `close_at`, `merge_at`, `red_to_close`, `close_to_merge`, `red_to_merge`, `waiting`, `unobserved` (the steps not seen), `reviews` (`passed`, `refused`, `error` counts), `first_review_approved`, `refusals` (counts by code) and `errors`; `hook` and `ci` with `count`, `p50`, `p90`, `refusals`; `day` with `day`, `merged_locks`, `red_to_merge_median`, `waiting_median`, `first_review_approved_share`; `gap` with `line` and `reason`.
- *First.* A step's first `passed` is the one with the earliest `at`; equal times keep file order. An open lock still shows every duration whose two ends exist.
- *Percentiles.* p50 and every median are the median (the mean of the two middle values for an even count); p90 is nearest-rank. Ten samples 1..10 give p50 5.5 and p90 9.
- *Reviews.* The first review is the first `review` row that is a verdict (approved or changes requested), not `error` and not `reused`. The day's share is over the merged locks that have a first review.
- *Waiting* is from the last `ci` that passed for the lock before its `merge` to that `merge`.
- *Rows per lock.* A PR that delivers several locks gives each lock its own `lock` row with the PR's `pr` and `merge` times.
- *Ignored.* Rows with `escape: true` (a merge that skipped the gate) and blank lines are ignored. A trailing CR and a BOM at the start of the file are stripped; any other line that does not read as a JSON object is a `gap`.
- *Run log check.* The run-log fields above (`red`, `close` and `pr` rows, `lock`, `locks`, `base`, `default_branch`, `reused`) are valid rows for every reader of the log, including the battery's item 10 check.

The log covers what ran on this machine, and the report's first line says so, with the time of the first and last row. Reviews or CI that ran elsewhere (GitHub, another clone) are not guessed. Escapes stay out of this item.
