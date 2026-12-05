# A new suite reaches the base first (item 59)

A PR is judged by its base's config (section 4), so a `[[suite]]` added in the same PR as its first tests does not run in CI yet. Before item 59 nothing said so. In draken-platform PR #42 (2.13.1, 2026-10-28) the RED added the package `packages/jobs` with its tests and no suite: `red` locked 2 cases from the suites already configured and ran none of the 80 new tests, silently. The RED then added the suite and locked again, and `ci` refused `case(s) from lock … are missing from the report`, which reads as a filter problem. The way out was a separate PR that brought the package and its suite to main first. Item 59 changes no verdict: `red` warns, and `ci` names the cause.

**Suite identity.** A case id carries a suite prefix only when its suite has a non-empty `name` (`<name>:<case>`, section 6). Suites without one (no `name`, `name = ""`, the top-level form) add no prefix and are *unnamed*; item 59 never judges their cases.

**Reading suite names.** Wherever item 59 reads suite names from a `.shipcraft.toml` other than the working tree's, it reads the TOML alone, without the config's validation (`shipcraft_min`, legacy keys and the rest): every `[[suite]]` entry whose `name` is a non-empty string gives that name, and other entries are ignored. A file that cannot be read or is not TOML gives no names and turns off that diagnostic. Given a set of suite names, a case belongs to the longest name `n` of the set for which the id starts with `n:`; a case that starts with no `n:` belongs to none.

**Warnings are best effort.** Each warning is one line on stderr. A warning that cannot be computed (a git command, an object or a file that cannot be read, a path that is not UTF-8) is skipped for that path or as a whole, and a failed write to stderr is ignored. No warning ever refuses, changes an exit code, the lock, the run log (no field, row, result or code; `secs` still covers the whole command) or item 55's selection.

- **`red` warns about test files outside every suite's globs.**
  - A *test-named file* is a path whose last component matches, case-sensitively and as a whole string, one of `test_*.py`, `*_test.py`, `*_test.go`, `*.test.<ext>`, `*.spec.<ext>`, where `<ext>` is one of `js`, `jsx`, `mjs`, `cjs`, `ts`, `tsx`, `mts`, `cts` and `*` is any sequence of characters, empty included (a leading dot is an ordinary character).
  - Candidates are item 55's changed paths (same base, `--base` included, and the same two git commands), computed even when `--all`, `--redo` or a fallback means the run is not narrowed. A candidate must be a regular file in the working tree as `lstat` sees it; anything else (deleted, a symlink, a folder, unreadable) is not one. When the base or either list cannot be read, there is no warning.
  - `red` warns about every test-named candidate that matches the globs of no suite of the working tree's config, matched as protection matches them (relative to each suite's `root`): `shipcraft: warning: <n> changed test file(s) match no suite's globs and are not locked: <paths>; widen a suite's globs, or add a [[suite]] for them (when the base has a .shipcraft.toml, CI judges a PR by the base's, so a new suite goes in a PR of its own first)`. `<paths>` are repository-relative, distinct, in byte order, with the list formatting of refusals that name cases (truncation included).
  - It is printed after the config is read and validated and before `[build]` or any suite `check` runs. A refusal before that point prints no warning.
- **`red` warns about locked suites the base does not have.**
  - The *base config* is the `.shipcraft.toml` at the commit that item 55's base ref resolves to (the ref itself, not the merge base), the same file `ci` reads as `origin/<base>`. Its suite names are read as above. When the ref does not resolve, or that commit has no `.shipcraft.toml`, or its text is not TOML, there is no warning.
  - After `red` writes a lock, or `--redo` rewrites one (never on a refusal, and not when `--redo` leaves the lock as it was), it warns about every named suite of the working tree's config that has a case in the lock's `cases` and whose name is not among the base config's suite names: `shipcraft: warning: the lock has cases in suite(s) absent from <ref>'s .shipcraft.toml: <names>; CI judges a PR by its base's config and will refuse them as case-missing; bring the suite to <ref> in a PR of its own, then rebase this branch`. `<names>` are distinct, in byte order, with the same list formatting.
  - A suite whose name is in the base config counts as present, even if its command, root or globs differ.
- **`ci` names the cause of `case-missing`.**
  - The *lock's suites* are the suite names, read as above, of the `.shipcraft.toml` at the commit being checked (the commit whose lock is being judged, as today's check walks them). When that file is missing or gives no names, there is no diagnosis and the refusal is today's. A missing locked case is *of an absent suite* when it belongs (Suite identity) to a name of the lock's suites that is not a suite name of the config `ci` judges with.
  - When the lock's missing cases include any of an absent suite, the refusal keeps the code `case-missing` and reads: `case(s) from lock <path> belong to suite(s) that the .shipcraft.toml CI judges with does not have: <names> (<n> case(s))`, where `<names>` are distinct, in byte order, with the list formatting of refusals that name cases, and `<n>` counts the distinct missing cases of those suites. `Why:` CI runs the suites of the config it judges with, the base's for a PR, so a suite that is only in this branch's config does not run. `Next:` if the suite is new in this branch, bring the `[[suite]]` entry to the base in a PR of its own, with the package and at least one passing test (or a runner set to pass with no tests), so the base can run it; merge it, then rebase this branch and run `shipcraft ci` again.
  - This text takes precedence only inside that lock's missing-case check: cases of present suites missing from the same lock show on the next run. Every earlier refusal, and the order in which locks are checked, are unchanged.
  - Missing cases of no absent suite refuse as today, with today's text.
- **Docs.** The README's configuration section says how to add a package with a new suite when the base already has a `.shipcraft.toml`: first the suite in its own PR, with one passing test, then the RED.

**Unchanged.** Every verdict and exit code, the hook (which judges with the commit's own config) and every other refusal and its text.

**Battery.** No case asserts on what changes. `v1-22.sumiu-comando`, `v1-22.sumiu-parcial`, `v1-22.sumiu-sc2` (today's `case-missing` text), `v1-38.red-event`, `v1-38.red-refusal` and `v1-55.*` must hold unchanged.

**Versions.** The item raises the binary to 2.15.0. No lock or config field changes.

**Known limits.**
- Globs say what is protected, not what runs. A test file inside a suite's globs that the suite's command never collects (`pytest tests/unit`, a vitest `projects` list, a Go package pattern) gets no warning, and a file outside the globs that the command does collect still gets one.
- A test file named by none of the patterns gets no warning.
- Unnamed suites are never judged. Turning a top-level suite into a named `[[suite]]` changes every case id, and a rebase does not repair locks written before; the `ci` text then shows the new name as absent.
- A suite that keeps its name and changes its root or command so that it reaches the new package is present for both checks, and `ci` refuses with today's text.
- The second warning reads the base ref as this clone last fetched it.
- A suite renamed in the PR reads as absent from the base.
- `ci` attributes cases with the suite names of the commit being checked. A lock closed earlier on the branch, whose suite a later commit renamed, gets today's text.
