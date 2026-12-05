# The release publishes the binaries CI tested (item 78)

POC-023 ran `release-shadow.yml` beside `release/publish.sh` on two releases. On 2.25.0 the CI path was ready 12.6 min earlier, and on 2.30.0 20.0 min earlier. The battery verdicts were identical (2488/2488 and 2694/2694), with the same version line and the same smoke run. Its automatic rule says keep (2026-10-31). Today `publish.sh` builds both targets on the releaser's Mac and runs the whole battery there (item 21's release cases, `v1-21.release-*`). This item makes it publish the binaries the shadow workflow built and tested at the tagged commit. The local path stays as an explicit fallback.

1. **The CI path, by default.** `release/publish.sh <version>` keeps every check item 21 makes before building, with their three-line refusals:
   - the version syntax;
   - macOS;
   - the tools on `PATH`;
   - HEAD equal to the remote's `main`;
   - a clean tree;
   - the version equal to `nucleo/Cargo.toml`'s;
   - the tag still free on the remote.

   It also keeps the `publish.sh: <tag> from commit <sha>` line. Then, instead of the fresh checkout, the build and the battery, it does the following inside its temporary work folder (`shipcraft-publish.XXXXXX` under `${TMPDIR:-/tmp}`, removed on exit, as today). Every refusal in this point is item 21's three-line form with exit 1. It happens before any `gh release create`, so nothing is published.
   - **The repository.** Every `gh` call of the script (run lookup, download, release create, release delete) passes `-R github.com/<owner>/<repo>`, whatever `GH_HOST` says, resolved once from `git remote get-url origin` (`git@github.com:<o>/<r>(.git)`, `https://github.com/<o>/<r>(.git)` or `ssh://git@github.com/<o>/<r>(.git)`). Any other URL refuses. This changes item 21's create and delete, which inferred the repository, on both paths, `--local-build` included; their behavior is otherwise kept.
   - **The run.** It runs `gh run list -R <repo> --workflow release-shadow.yml --branch main --event push --commit <sha> --json databaseId,status,conclusion --limit 20`.
     - The output must be a JSON array of objects, each with a positive integer `databaseId` and string `status` and `conclusion` (`conclusion` may be the empty string while running). Anything else refuses, naming the output as unreadable. A failing `gh` refuses (`could not list the release-shadow runs`).
     - It takes the first row, in the CLI's own newest-first order, whose `status` is `completed` and `conclusion` is `success`. It is chosen once: an older run is never tried after a later failure.
     - No such row refuses (`no successful release-shadow run for <sha>`). Its Next names waiting for the push run, `gh run rerun` of the failed push run, and `--local-build`.
   - **The artifact.** It runs `gh run download <id> -R <repo> -n shipcraft-darwin-<sha> -D <work>/ci`. The folder must then hold regular files (`lstat`, no symlink) `aarch64-apple-darwin/shipcraft` and `x86_64-apple-darwin/shipcraft`, and a `SHA256SUMS` with exactly one line for each of those two paths, in `shasum` format (64 lowercase hex, two spaces, the path) and no other line. `shasum -a 256 -c SHA256SUMS` run in that folder must exit 0. A failed download, a missing or non-regular binary, a malformed, missing or duplicate checksum line, or a failed check refuses, naming the run. The binaries are then given mode 755.
   - **The version line.** The host is read as item 21 reads it (`sysctl -n hw.optional.arm64`; `1` means arm64, including under Rosetta). On arm64, `aarch64-apple-darwin/shipcraft --version` must exit 0 with stdout exactly `shipcraft <version> (<first 12 characters of the pinned commit>)` and a newline; stderr is ignored. Anything else refuses. When the query does not answer `1` the check is skipped, as on an Intel Mac, and the notes say so.
   - **Packaging and publishing.** As item 21 does today:
     - one `tar.gz` per target, holding only the executable `shipcraft` (a copy of the downloaded binary);
     - a `SHA256SUMS` over the two archives;
     - `gh release create`, with the same handling after creation: a release whose URL came back is deleted on a later error; with no URL, nothing is deleted and the three-line inspection guidance is printed.

     The release notes say that the battery ran green in release-shadow run `<id>` (5 macOS shards, against the uploaded arm64 binary), and that the x86_64 binary was only built. The script writes nothing in the repository's working tree, runs no battery and runs no fixture command.
2. **`--local-build`.** `release/publish.sh <version> --local-build` is item 21's path, unchanged: a fresh checkout of the pinned commit, both builds, the whole battery against this machine's target (with `acceptance/reuso.sh`'s reuse), packaging and publishing, with today's notes. Any other second argument, or more than two, is the usage refusal.
3. **Current behavior** on the paths this item touches (rule 14):
   - The checks before building, their three-line refusals, the start line, the temporary work folder under `${TMPDIR:-/tmp}` removed on exit, exit 2 when it cannot be made, exit 130 on INT or TERM, and that a refusal before `gh release create` publishes nothing: keep.
   - With one argument, the fresh checkout, both local builds and the local battery: change, as point 1 says. With `--local-build`: keep. That includes the battery's own effects: its logs and fixture work under the caller's `TMPDIR`, pruning of older work, the `~/.cache/shipcraft-acceptance/<tree-id>` result and the attempted `acceptance/local` status on a green full run (a failure there only warns), and what its fixtures meet (run-log rows, locks, closing commits, suites on a copy or in the tree).
   - Packaging (only the executable, one archive per target, `SHA256SUMS`), `gh release create`, deleting a half-made release whose URL came back, the three-line guidance when no URL came back, and the final `publish.sh: <tag> published at commit <sha>: <url>` line: keep.
   - It publishes nothing to brew, crates.io or npm: keep. `release/npm.sh` reads the GitHub release, so it is unchanged.
   - `install.sh` and the installation cases (`v1-21.instala-*`, `v1-21.remove`): keep.
   - `release-shadow.yml`: keep its jobs, artifact name and layout, and its `retention-days: 30`. Only its header comment changes.
4. **Touches.**
   - **Assertions that change:** these ten cases now run `publish.sh` with `--local-build`, through the shared helper in `acceptance/tools/item21.py`, and keep every assertion: `v1-21.release-comum`, `release-prefixo`, `release-preso`, `release-build`, `release-bateria`, `release-rollback` and `release-incerto`, and item 37's `v1-37.release-comum`, `release-prefixo` and `release-preso`, which run the same helper and keep their archive and xattr checks. Item 37's probe that `dest.chmod(0o755)` appears exactly once in the helper may be adjusted only if the helper's insertion point moves. `acceptance/pontos/21.md` and `37.md` describe the fresh-checkout path as the `--local-build` fallback. The cases that refuse before the build (`release-formato`, `release-suja`, `release-versao`, `release-head`, `release-tag`, `release-remoto`, `release-tags-falha`) stay unchanged and run without the flag. Their fake `gh` gains `-R` handling only if the refusal happens after a `gh` call. The fixture's fake `git` may answer `remote get-url origin` with a synthetic `https://github.com/<o>/<r>.git` URL, while clone, push and `ls-remote` keep using the real local bare origin; nothing reaches the network.
   - **Must keep passing unchanged:** `v1-21.versao-fora`, `v1-21.versao-min-numerica`, every `v1-21.instala-*` case and `v1-21.remove`.
   - **New cases:** the CI path with a fake `gh` that answers `run list` and `run download` with the real JSON and artifact shapes:
     - a successful run is published, with downloaded binaries that lack the execute bit;
     - no run, a running run and a failed run refuse;
     - a `gh` failure refuses;
     - a missing or non-regular binary, a checksum mismatch, and a `SHA256SUMS` missing a line or holding an extra one refuse;
     - unreadable `run list` output refuses;
     - an origin URL that is not GitHub refuses;
     - a version line naming another commit refuses;
     - the Intel host skips the version check;
     - `--local-build` takes item 21's path;
     - a wrong second argument gets the usage refusal.
     Every refusal before `gh release create` publishes nothing.
5. **Measure and revert.**
   - **Metric:** release ready (the tag published) at most 15 min after the merge to main, on the next 3 releases.
   - **Revert:** `--local-build` for one release; a PR that restores the previous `publish.sh` for good.
6. **Known limits.**
   - The battery runs against the arm64 binary only, as it did locally on an arm64 Mac. The x86_64 binary is built in CI and not tested.
   - The workflow keeps artifacts 30 days (`retention-days: 30`). After that, a successful run may still be listed while its artifact is gone, so the download refuses. Rerun that push run (`gh run rerun <id>`), which keeps its `push` event, or use `--local-build`.
   - The binaries are not reproducible builds: the published bytes are CI's, not a local rebuild's.
