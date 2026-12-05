# The suite in the project's own GitHub checks (item 62)

Shipcraft's own repository runs its battery in GitHub Actions as 10 parallel shards behind one required check, `acceptance` (about 4 minutes). With `ci = "github"` before this item, `shipcraft/ci` had to come from a workflow that runs `shipcraft ci`, and `shipcraft ci` runs the whole suite in one process: it requires every locked case in one report, so it cannot be split into shards. Measured on 10-29: 1245 s for the battery in one run on this machine, against about 4 minutes sharded. The only way to keep the shards was `ci = "off"`, which reads as "no CI" while CI does run. Item 62 lets a project say that its suite runs in GitHub checks it already has, and makes `shipcraft/ci` the commit re-check alone.

**What `ci` means.** `[execution] ci` says only where CI runs: `local` (this machine, through `shipcraft pr`), `github` (the project's GitHub Actions) or `off` (CI does not run, and the gate does not require it). It never says what runs; `suite_checks` does.

**The key.** `[execution] suite_checks` is a TOML array of strings, the names of GitHub checks that run the project's suite, its `[build]` and its suite `check`s. Absent means `[]`, today's behavior everywhere.
- It is read and validated by the reader and at the point of item 47, after `ci`, `review` and `merge`, and refuses `execution-invalid` naming the key when:
  - the value is not an array, or an element is not a string;
  - an element is empty, holds a control character (U+0000 to U+001F or U+007F), starts or ends with a character Rust's `char::is_whitespace` accepts, or equals an earlier element byte for byte;
  - an element is `shipcraft/ci` or `shipcraft/review`;
  - the array is not empty and `ci` is not `"github"`;
  - the array is not empty and `shipcraft_min` is not a TOML string of two or three dot-separated runs of ASCII digits that compares at or above `2.18` by today's `shipcraft_min` comparison (a binary older than 2.18 ignores the key, so the project must keep those binaries out). Today's `shipcraft-min` refusal, which comes before item 47's checks, keeps its place: a `shipcraft_min` above the running binary refuses `shipcraft-min` first.
- The value judged is the one in the config the command already judges by: for `pr` and `merge` the PR base's; for `ci` the config of `--base` with today's fallback; for `status` the working tree's.

**Reading a check at a commit.** For a commit `<sha>` and a name, shipcraft makes two `gh` calls and decodes each stdout as one JSON document:
- check runs: `gh api "repos/{owner}/{repo}/commits/<sha>/check-runs?check_name=<name, percent-encoded>&filter=latest&per_page=100"`. The response must be an object with an integer `total_count` and an array `check_runs` whose length equals `total_count`; each element must be an object with a string `name`, a string `status` and a `conclusion` that is a string or null. The runs whose `name` equals the name byte for byte are its matches.
- commit statuses: `gh api "repos/{owner}/{repo}/commits/<sha>/status?per_page=100"` (GitHub's combined status, one newest status per context). The response must be an object with an integer `total_count` and an array `statuses` whose length equals `total_count`; each element must be an object with a string `context` and a string `state`. The statuses whose `context` equals the name byte for byte are its matches.

The name is **unreadable** when either call fails or either response breaks its shape above. Otherwise it is **failed** when a match is done and not successful (a run with `status` `completed` and a `conclusion` other than `success`, null included; a status `failure` or `error`); else **pending** when a match is not done (a run whose `status` is not `completed`; a status whose state is not `success`, `failure` or `error`); else **green** when at least one match exists; else **missing**. Every match counts: two producers that report the same name must both be green.

**CI is green at a head** when `shipcraft/ci` is `success` there, read as today, and, when `suite_checks` is not empty, every name in it is green there. `pr` and `merge` use this one rule.

**`shipcraft merge`.** With `suite_checks` not empty, the gate checks `shipcraft/ci` first, as today, then each name in config order, then the review as today. The first name that is not green refuses `merge-without-ci` with the reason `PR #<n> has no green check <name> at its HEAD (<short sha>): <failed|pending|missing|unreadable>`; Why: merging requires the project's suite green on the latest PR commit; Next: wait for the check or fix what failed, then run `shipcraft merge <n>` again. `--no-review` still waives the review only.

**The merge is pinned to the head it checked.** `shipcraft merge` runs `gh pr merge <n> --merge` (or `--squash`) `--match-head-commit <head>`, where `<head>` is the `headRefOid` its gate read. If the PR moved, GitHub refuses and `gh` fails: shipcraft writes no `merge` row for that run and exits as it does today on a `gh` failure, with a message that names `<head>` (a `--no-review` comment already posted stays). This holds whatever `ci`, `review` and `suite_checks` are, and removes item 42's known limit that `shipcraft merge` does not pin the PR head it checked.

**`shipcraft pr` with `ci = "github"`.** When it waits before the review (today: `review = "local"`), each poll reads `shipcraft/ci` and every suite check, and it waits until CI is green at HEAD, up to `ci_timeout`, polling as today. At each poll, a failed `shipcraft/ci` or any failed suite check stops the wait as `ci-github`, naming `shipcraft/ci` or the first failed name in config order. An unreadable suite-check name is read again at the next poll; a failure to read `shipcraft/ci` stops `pr` as it does today. When the limit passes, the wait stops as `ci-github-no-status`, naming every context still not green with its state (`shipcraft/ci` first, with its state as read today; then the suite checks in config order, each `pending`, `missing` or `unreadable`). The limit is checked between polls, so one poll's calls can run past it. Both stops keep today's exit code, statuses and rows.

**`shipcraft ci` re-checks commits and leaves the suite to the checks.** When the config the run judges by has `suite_checks` not empty, `shipcraft ci`:
- checks every commit of the range exactly as today (lock transitions, sealed file hashes, the config under an open lock, hook integration files, the default-branch squash rule), with every refusal that part has today;
- judges docs only as today (`docs_only` keeps its value);
- then prints exactly one line, `shipcraft: suite not run here: it runs in the GitHub check(s) <names joined with ", ", in config order> ([execution] suite_checks)`, in place of `docs only: the suites do not run`, and runs no `[build]`, no suite `check` and no suite command; `build-dirty-tree` is not reached and no copy of HEAD is made;
- does not judge what needs the suite's report at HEAD: `lock-not-closed`, `case-broke`, `lock-closed-red`, `red-already-passes`, `case-missing` and `suite-red` are not reached, and a lock open at HEAD is accepted as an open cycle;
- on the default branch still runs the escape check, unchanged;
- then prints `shipcraft: CI ok.` and item 44's last line for the config's `ci`.

Every `ci` row of the run log has `suite_in_checks`, a JSON boolean: `true` when the run printed the line above, else `false` (refusals and errors before that point included).

**`shipcraft status`.** With `suite_checks` not empty, the layers line reads `ci github (suite in GitHub checks: <names joined with ", ">)` where it reads `ci github` today; otherwise unchanged.

**What `shipcraft/ci` proves, with `suite_checks`.** That every commit of the PR passed the commit checks the hook makes that need no test run: locks opened and closed only as `red` and the hook write them, sealed files unchanged under an open lock, the config unchanged under an open lock, hook integration files unchanged. What the suite proves at HEAD (locked cases pass, nothing else broke) comes from the named checks. Section 1's "CI repeats every check" holds for `ci` without `suite_checks`; with it, CI is `shipcraft/ci` plus the named checks.

**Docs and the config `init` writes.** `init` writes, above `[execution]`, these comment lines in place of today's one:
```
# where each layer runs: "local" = on this machine, started by shipcraft pr; "github" = in this
# project's GitHub Actions (docs/github-ci.md); "off" = it does not run and shipcraft merge does not
# require it. shipcraft/ci re-checks every commit of the PR and runs the suite at its HEAD,
# unless suite_checks names GitHub checks that run the suite (docs/github-ci.md).
```
`init` writes no `suite_checks`, and a second `init` that keeps an existing config does not rewrite its comments. `docs/github-ci.md` gets a section for a project whose suite already runs in its own workflow:
- the named checks must run on `pull_request` and report on the PR head commit (GitHub Actions does), always run (no path filter that can skip them), run the project's `[build]` and `check`s too, and fail when any job they stand for fails or is cancelled: the section gives an aggregate job (`needs:` the suite jobs, `if: always()`, failing unless each needed job's result is `success`; a needed job may be `skipped` only when a scope job that itself succeeded says, in an output the aggregate reads, that there was nothing for it to run, so a job skipped because a prerequisite failed fails the aggregate), the shape of Shipcraft's own `acceptance` gate (`scope` must succeed; `linux` may be skipped only when `scope` reports mode `none`);
- each name must be unique across the project's workflows and integrations;
- one reader decides which job publishes `shipcraft/ci`: a step that reads `.shipcraft.toml` at the same commit the job passes as `--base` (the PR's base SHA on `pull_request`, the `before` SHA on `push`; `git show <that sha>:.shipcraft.toml`) with a TOML reader (Python's `tomllib`, present on GitHub's Ubuntu runners), not `grep`. A base without the file falls back to HEAD's, as today; a file that exists but cannot be read or parsed fails the step. The full-suite job (today's guide, whose `grep` step this reader replaces) runs only when `execution.ci` is `"github"` and `execution.suite_checks` is absent or empty; the re-check job only when `execution.ci` is `"github"` and `execution.suite_checks` is a non-empty array. So exactly one job publishes `shipcraft/ci` for a PR, chosen by the config that judges it;
- the re-check job: the guide's workflow without the language setup, checking out `pull_request.head.sha` with `fetch-depth: 0`, `--base` the PR's base SHA, with `GH_TOKEN` and the guide's permissions kept (the default-branch squash rule and the escape check read GitHub);
- the order: first a PR that adds the re-check job and the reader above (the re-check job runs nothing while the base's `suite_checks` is empty; a project whose base already has `ci = "github"` keeps its full-suite job, language setup included, gated by the same reader), then a PR that sets `ci = "github"`, `suite_checks` and `shipcraft_min = "2.18"` (it is still judged by its base's config); after it merges, PRs are judged the new way and a later PR may remove the old full-suite job; then make the named checks and `shipcraft/ci` required where GitHub protects branches.

**Unchanged.** `ci = "local"` and `ci = "off"`; `ci = "github"` without `suite_checks`; how `shipcraft/ci` and `shipcraft/review` are read; `review`; the escape check, which still judges merged PRs by `shipcraft/ci` and `shipcraft/review` only; `init --github`, which still marks `shipcraft/ci` and `shipcraft/review` as required (not the suite checks).

**Known limits.**
- Which tests ran is the named checks' business: a check that runs a subset (by impact, as Shipcraft's own `acceptance` does) or skips a locked case is trusted, and so is whether it ran `[build]` and `check`.
- At HEAD, a lock left open while its cases pass (`lock-not-closed`, a sign of `--no-verify`) and a locked case missing from the run (`case-missing`) are not caught.
- A provider that reports its check on GitHub's test-merge commit rather than the PR head never makes the name green: it waits or refuses.
- The escape check does not read the suite checks, so a merge through GitHub's button with a red suite check and a green `shipcraft/ci` is not recorded as an escape.
- A name with more than 100 matching check runs, or a commit with more than 100 status contexts, is unreadable.

**Versions.** The binary goes to 2.18.0. No lock field changes; `suite_checks` is a new optional config key.

**Battery.**
- `v1-59.ci`, `v1-59.ci-mixed`, `v1-59.ci-present`, `v1-59.ci-unreadable`, `v1-59.ci-bad-config`, `v1-59.ci-longest`, `v1-59.ci-remedy` and `v1-59.files-many` assert the exact key set of the `ci` row: the RED adds `suite_in_checks` to it, and nothing else.
- `v1-42.squash` asserts `--squash` and no title or body, not the whole argument list: it must hold.
- The `gh` stub (`acceptance/stubs/gh`) enforces `--match-head-commit` against the PR's live head as GitHub does, and serves check runs (with `check_name` and `filter=latest`) and the combined status from state a case sets; `acceptance/README.md` lists both.
