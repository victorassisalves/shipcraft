# Scripts for working on Shipcraft itself

Run them from a checkout of this repository. None of them is part of the product.

- `release.sh <version>`: waits for the `acceptance.yml` push run of the merge commit on main and, once it is green, publishes on GitHub and npm (`release/publish.sh <v> --local-build`, then `release/npm.sh <v>`), detached. It releases the checkout that holds it (`SC_RELEASE_REPO_DIR` overrides that). `release.sh --status <version>` prints the last status line (`done` or `failed: <why>` at the end).
- `release-test.sh`: tests `release.sh` with a fake repository, a fake `gh` and fake publish scripts. Run it after any change to `release.sh`.
- `merge-main.sh`: merges `origin/main` into the current item branch, resolving only version lines by script, then stops if the merge removed a line of `docs/spec.md` or `docs/spec/`.
- `pr-merge.sh [--title <t>] [--body <file>]`: `shipcraft pr`, then `shipcraft merge` as soon as it exits 0.
- `pr-size.sh [limit]`: prints the branch's product lines against a limit.
- `rule-changes.sh [base] [head]`: lists the rule files and exception lists the branch changes, for the PR body.
