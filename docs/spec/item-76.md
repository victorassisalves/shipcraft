# `report` with DORA (item 76)

Item 38's `report` measures the flow per lock from the run log alone. Three gaps show on this repository and on adopters:
- A lock merged through `gh` or the GitHub page has no `merge` row, so the report calls it `open` although its PR is on main.
- With `ci = "github"` there is no local `ci` row, so the waiting time is always empty.
- The report says nothing about releases, so DORA's keys live only in our private `metrics/dora.py`.

Victor's decision (2026-10-31): a local DORA readout in the product, from the run log, the git tags and the locks (item 75's fix data). A key without data says so with a count, and never guesses. Our private `dora.py` and `item-times.tsv` stay as they are. Reading CI and merge times from GitHub (`--github`) is a separate item (79): its spec review showed it needs its own readers (paginated checks, required-component completion, the config each PR was judged by). This item reads no network, and the waiting gap stays open here.

1. **What `report` reads.**
   - **The run log**, by item 38's rules, unchanged: found by walking up from the current folder (a `.git` file and `commondir` included), missing or unreadable read as empty, lossy UTF-8, BOM and CR stripped, blank lines skipped, `escape: true` rows ignored, gaps reported.
   - **Git**, through the `git` on `PATH`, read-only, from the repository the run log belongs to. Nothing is fetched:
     - every git call is `git -C <root>`, where `<root>` is the folder holding the `.git` (folder or file) the run log was found through, whatever the caller's folder; paths below are relative to that root;
     - every git call runs with `GIT_NO_LAZY_FETCH=1` and `GIT_TERMINAL_PROMPT=0` in its environment, and without every repository-selecting variable `git rev-parse --local-env-vars` names (`GIT_DIR`, `GIT_WORK_TREE`, `GIT_COMMON_DIR`, `GIT_INDEX_FILE`, `GIT_OBJECT_DIRECTORY`, `GIT_ALTERNATE_OBJECT_DIRECTORIES` and the rest), plus `GIT_CEILING_DIRECTORIES`, so an inherited environment never selects another repository;
     - first, `git config --get-regexp '^(extensions\.partialclone|remote\..*\.promisor)$'`. A partial clone (where a promised object would be fetched from the remote) is any line for `extensions.partialclone` with a non-empty value, or any `remote.<name>.promisor` line whose value is `true` (git's boolean spellings: `true`, `yes`, `on`, `1`, any case). Recent git sets only the latter. Then no other git read runs, and every git-derived value is `null` with the reason `partial clone: report reads no network`. Exit 1 with no output means not a partial clone.
     - then `git rev-parse --is-shallow-repository`. `true` (a shallow clone, where ancestry and tag history are incomplete) means no other git read runs, and every git-derived value is `null` with the reason `shallow clone: history incomplete`. `false` goes on; anything else is a failure.
     - *The default branch*: the first of `refs/remotes/origin/HEAD`, `refs/remotes/origin/main`, `refs/heads/main`, `refs/heads/master` for which `git rev-parse --verify -q <ref>^{commit}` prints a commit. Its exit 1 with no output means that ref is absent and the next is tried; it is not a failure. None present: every git-derived value is `null` with the reason `no default branch`. The report names the ref used.
     - *Release tags*: `git for-each-ref refs/tags --format='%(refname:strip=2)'`, keeping names `v<X>.<Y>.<Z>` (decimal parts without leading zeros). For each, `git rev-parse --verify -q refs/tags/<name>^{commit}`: a commit printed is its commit; exit 1 with no output (a tag on a blob or tree, as an imported tag can be) means not a release and the tag is skipped, not a failure. A release is such a tag whose commit is an ancestor of the default branch (`git merge-base --is-ancestor`; exit 1 means not an ancestor, not a failure). A release's time, in Unix seconds:
       - its tagger date, from `git for-each-ref refs/tags/<name> --format='%(objecttype) %(taggerdate:unix)'`, when the object type is `tag` and the date is present;
       - else (a lightweight tag, or an annotated tag without a tagger line) its commit's committer date, from `git -c log.showSignature=false log --no-show-signature -1 --format=%ct <commit>` (no signature verifier is ever started);
       - output that is not a decimal integer is a failure.
     Releases are ordered by that time; ties by version, comparing major, then minor, then patch as decimal numbers of any length (no leading zeros, so the longer is larger, else byte order). Tag strings are never compared lexically.
     - *Lock files* at a commit: `git ls-tree <commit> -- .shipcraft/locks/` and `git cat-file blob <commit>:.shipcraft/locks/<id>.json`. A path absent at a commit is absent, not a failure.
     - *A failure* (git not found, a non-zero exit other than the ref-absent, non-commit tag and ancestry "no" answers above, a missing object, unreadable output, a release without a readable time) makes every git-derived value `null` with the reason in the report's `git` field. The rest is item 38's. `report` still never refuses and exits 0.
   - **A lock file** is read only when it is a valid lock by this binary's rules (format 2, 3 or 4, seal included, item 75). An invalid one counts as unreadable for that lock, never as a feature.
2. **Lock states and fix data.**
   - **Lock rows.** One lock row per lock id found in the run log, in first-seen order as today, then one per lock file at the default branch's tip that the log does not name, in id byte order. The latter have no run-log times.
   - **The DORA population** is wider than the rows: every lock id found in the log, at the default branch's tip, or at any release tag. A lock removed after it shipped still counts for the release that shipped it.
   - **State.** `merged` when its `merge` row passed (as today). Otherwise `merge_not_observed` when its lock file is at the default branch's tip, else `open`. A `merge_not_observed` lock keeps empty local merge times, and the day rows count only `merged` locks, as today.
   - **Change kind.** `change_kind` is the `kind` of its valid lock file at the default branch's tip, else at the latest release tag that holds it, else at HEAD, else in the earliest passed non-redo `red` row (ties in file order). It is `null` when none says, or the lock read is format 2 or 3. `reported_at` and `fixes_release` come from the same source, else `null`.
3. **The DORA object.** `--json` prints one line `{"kind":"dora", ...}` after the `day` lines and before any `gap` line, also when the log is empty. The text output prints a `DORA` block after the days, with the same content. Durations are seconds. Medians and p90 are item 38's. The fields:
   - `"git"`: `{"default_branch": "<ref>" | null, "releases": <int> | null, "reason": null | "<line>"}`. `releases` is the repository total of release tags on the default branch, whatever `--since` says; the text block's coverage line and `deploys.n` give the releases read.
   - `"since"`: the `--since` tag, or `null`.
   - **The releases read:** every release tag, or with `report --since <tag>` those whose time is at or after that tag's. `--since`'s value is checked in this order:
     - not of the `v<X>.<Y>.<Z>` grammar above: the usage refusal, exit 2, before any git read;
     - git evidence unavailable (any of point 1's `null` reasons): the report prints as usual with `since` kept, every DORA metric `null` with that reason, exit 0;
     - git read, and the name is not among the release tags: `report: --since <tag> is not a release tag on <default branch>` on stderr, nothing on stdout, exit 2. A release *ships* the locks whose release it is, a lock's release being the earliest release by time whose tree holds its lock file (first appearance only). The *shipped locks* are those shipped by the releases read.
   - Every metric below is `{"value": ..., "n": <int>, "missing": <int>, "reason": null | "<line>"}`. `value` is `null` whenever `n` is 0, or a rule below says so, and `reason` then says why.
   - `"deploys"`: `value` is `{"count", "first", "last", "per_day"}`, where `per_day` = count ÷ ((last time − first time) / 86400), or `null` with fewer than 2 releases or a zero span. `n` is the releases read and `missing` is 0.
   - `"lead_time"`: `value` is `{"median", "p90"}` of release time − RED time, over the shipped locks with a passed non-redo `red` row (the earliest). `n` is those samples. `missing` counts the shipped locks with no such row, and samples where the release is not after the RED, with the reason.
   - `"rework_rate"`: `value` is the share (0 to 1) of the releases read that ship at least one lock and ship a lock with `change_kind: "fix"`. `n` is the releases read that ship at least one lock. `missing` is the shipped locks with `change_kind: null`; when above 0, `value` is `null`.
   - `"time_to_recover"`: `value` is `{"median", "p90"}` of release time − `reported_at` (item 75's grammar and offset), over the shipped `fix` locks that have one. `n` is those samples. `missing` counts shipped `fix` locks without `reported_at`, and non-positive samples.
   - `"change_failure_rate"`: `value` is the share of the releases read named by the `fixes_release` of some shipped `fix` lock. `n` is the releases read. `missing` counts the shipped locks with `change_kind: null`, plus the shipped `fix` locks whose `fixes_release` is `null` or not a release tag; when above 0, `value` is `null`. Everything here is scoped to the releases read: with `--since`, a lock shipped before it neither names a failure nor counts as missing.
   - **The coverage lines.** The text block opens with two lines. The first gives the run log's span (first and last row) and says it holds this machine's runs only. The second gives the default branch, the releases read (and `--since`), and that lock rows without log times come from the branch tip.
4. **Current behavior** on the paths this item touches (rule 14):
   - `report`'s run-log reader, discovery, gaps, `meta`, per-lock times, reviews, local waiting, hook and `ci` stats, day rows, lock order (first seen in the log), `--json` one object per line, and exit 0 always: keep.
   - `main.rs` accepting only `report` and `report --json`: change, to `report [--json] [--since <tag>]` in any order. Any other spelling, or a repeated flag, still prints invalid arguments with the usage and exits 2. A `--since` naming a tag that is not a release is a new exit 2, as point 3 says; `report` otherwise never refuses.
   - "No git" (`v1-38.offline`'s trap) and "an empty log prints only `meta`": change, as points 1 and 3 say. No network: keep.
   - `open` for a lock merged without a `merge` row: change, as point 2 says.
   - `report` writes nothing, appends no run-log row, and runs no test, agent or network call: keep.
   - The standing effects the spec-review brief lists, met by the fixtures: keep.
5. **Touches.**
   - **Assertions that change, and nothing else in them:**
     - `v1-38.offline`: its git trap may now be called; it still asserts no network and no write (the partial-clone case adds a real-git check of both);
     - `v1-38.empty`, `missing-log`, `escape-only` and `blank-only`: exactly two objects now, `meta` then `dora`;
     - the shared allowed-kind list and the kind-order assertion in `acceptance/lib/item38.sh` (used by `timeline` to `nonobject`): `meta`, `lock`, `day`, `dora`, `gap`, in that order;
     - `acceptance/pontos/38.md`'s "no git" and "only meta" readings;
     - any `v1-38.*` fixture whose lock file sits at the default branch's tip without a `merge` row, which now shows `merge_not_observed`. The RED lists each.
   - **The version:** 2.34.0 in §11 (2.32.0 was never released; item 80 took 2.33.0 on main first), `v1-62.version` and the other version cases item 69 lists.
   - **Must keep passing unchanged:** every other `v1-38.*` assertion; `v1-46.report-zero` and `v1-46.report-count`; item 54's reused-review cases; item 75's cases (`v1-75.*`); item 10's run-log check. No item 62 reader is used.
   - **Shared lock reader, kept:** item 43's validity and canonical-seal rules, which `report` now applies when it reads a lock (`v1-43.seal`, `rewrite`, `legacy-close`, `mixed`, `legacy-prefixed`, `open-bare`, `open-uppercase`, `open-short`, `open-prefix`, `open-whitespace`, `closed-bare`, `closed-uppercase`, `closed-short`, `closed-prefix`, `closed-whitespace`) keep passing unchanged. Only what is done with an invalid lock differs: the gate refuses, and `report` treats it as unreadable for that lock.
   - **New cases** use fixture repositories with real annotated and lightweight tags, a release line where a lock ships, format 3 and format 4 locks (feature and fix, with and without `reported_at` and `fixes_release`) (including a closed lock removed after its release), run logs written by the battery, a default branch reached through `origin/main` only and through local `main` only, `--since` (valid, malformed, not a release, git unavailable), a tag on a blob, an annotated tag without a tagger line, two releases in the same second (`v1.9.0` and `v1.10.0`), `report` run from a package subfolder (same output as at the root), `report` with `GIT_DIR` and `GIT_WORK_TREE` pointing at another repository (same output as without them), a signed commit with `log.showSignature=true` and a recording `gpg.program` that is never started, a real shallow clone (`--depth=1`) that gets no DORA readout, and a real partial clone (`git clone --filter=blob:none` from a local origin with `uploadpack.allowFilter`) where `report` fetches nothing and writes no object.
6. **Measure and revert.**
   - **Metric:** on this repository, `report --since <the first release all of whose shipped locks were red as format 4>` (likely v2.32.0; v2.31.0 still ships format 3 locks red before item 75) gives `deploys`, `lead_time`, `rework_rate` and `change_failure_rate` with `missing` 0 once a release after it ships, and each item's RED→release within one minute of `metrics/dora.py`.
   - **Revert:** a release that drops the DORA object, the git reads and `--since`, and restores item 38's `open`.
7. **Known limits.**
   - One release line: tags are `vX.Y.Z` at the repository root. Monorepo or package tags (`@acme/api@2.1.0`, `services/api/v1.2.0`) are not read, and a backport to an older line is counted at its own tag time.
   - A tag's time is when it was tagged (or committed), not when it was deployed.
   - Locks from before item 75 have no kind, so `rework_rate` and `change_failure_rate` read `null` while any of them ships within the releases read; `--since` starts the window after them.
   - The waiting time stays empty for `ci = "github"` projects until item 79.
   - A run log covers one machine: locks red elsewhere have no `red` time here.
   - A stale local default branch makes merged locks look `open`; nothing is fetched.
   - A partial or shallow clone gets no DORA readout; CI checkouts are usually shallow, so `report` is for a full local clone.

8. **Open, no case (the GREEN's audit, 2026-10-31).** Readings the spec leaves open; the code's choice stands, and no case pins it:
   - A `red` row's `kind`, `reported_at` and `fixes_release` are read one by one: a hand-written row with an invalid `kind` but a valid `reported_at` gives `change_kind: null` with that `reported_at`. `red` never writes such rows.
   - JSON `git.releases` is the repository total; the text coverage line counts the releases read (see point 3).
   - `default_branch` is the full ref name (`refs/remotes/origin/HEAD`), also in the `--since` refusal.
   - With no `.git` found, the reason is `no git repository found`.
   - An invalid lock file at the tip still makes a lock row and `merge_not_observed`; only its fix data falls through to the next source.
   - `--since` reads by time: a release tagged in the same second as the `--since` tag is read even when it sorts before it.
   - A `red` row without a numeric `at` is ignored as a source of fix data and of lead time.
   - A negative tag or commit time is accepted as a decimal integer.
   - `extensions.partialclone` set with no value is not a partial clone.
   - The cleared environment variables are a fixed list (today's `git rev-parse --local-env-vars` plus `GIT_CEILING_DIRECTORIES`), not read at run time.
