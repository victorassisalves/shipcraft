# `init` for a project-local install (item 58)

Before item 58, `init` wired the hooks to the binary that ran it: plain git hooks named its absolute path, and lefthook, husky and the pre-commit framework a bare `shipcraft` found on `PATH`. Every project on a machine then used the machine's one binary. Upgrading it upgraded every project at once and without a commit: draken-platform ran three versions in one day (2026-10-28) while its owner believed it was on 2.11.0. A Node project can instead pin Shipcraft as a dev dependency (`pnpm add -D shipcraft`), so the version is in its lockfile.

- **When the install is the project's.**
  - `init` canonicalizes two paths with the filesystem (symlinks resolved): the binary running it, and the repository's working-tree root as `git rev-parse --show-toplevel` gives it.
  - The install is the project's when the binary's path, compared component by component, is under `<root>/node_modules/`, and `<root>/node_modules/.bin/shipcraft`, with symlinks followed, is a regular file the user can execute.
  - Otherwise the hooks are wired as today, and nothing new is printed: an install elsewhere (`install.sh`, `cargo install`), a path that cannot be canonicalized, or a `.bin/shipcraft` that is missing, not a regular file or not executable.
  - An install under a package's `node_modules` (`packages/x/node_modules`) also keeps today's wiring, with one line: `shipcraft: installed under <dir>/node_modules; hooks call this binary by its path (only the root node_modules is wired as the project's)`.
- **What `init` writes then.** These are new integrations only. Integrations that already exist are kept as today.
  - **Plain git:**
    - The `commit-msg` hook runs `"$(git rev-parse --show-toplevel)/node_modules/.bin/shipcraft" check --commit-msg "$1"`. When that file is not executable, it prints `shipcraft: not installed in this checkout (node_modules/.bin/shipcraft): install the project's dependencies` and exits `1`: the commit is refused.
    - The `post-commit` hook runs `"…/node_modules/.bin/shipcraft" close`. When that file is not executable, it prints `shipcraft: not installed in this checkout (node_modules/.bin/shipcraft): the lock stays open; install the project's dependencies and run node_modules/.bin/shipcraft close` and exits `0`, as `close` does.
    - Both keep the `# shipcraft hook` marker.
  - **lefthook, husky 9, pre-commit framework:** the same commands as today, with `shipcraft` replaced by `./node_modules/.bin/shipcraft`, each tool forwarding the message file as today.
  - Before its closing guidance lines (items 25 and 27), `init` prints `shipcraft: hooks call this project's install (node_modules/.bin/shipcraft); upgrade it with your package manager`. It prints this only when it wrote these hooks.
- **Recognition.** `status` and a repeated `init` recognize the generated commands in both forms, `shipcraft …` and `./node_modules/.bin/shipcraft …`, and the plain hooks in both forms. They do so whether or not the dependencies are installed when they look. This is the one change outside `init`.
- **Unchanged.**
  - `shipcraft_min` is still written as the running binary's `major.minor`.
  - Every other command, the run log, and the hooks and configs of projects already integrated.
  - To move an integrated project to its own install, remove the old hooks and run `init` again.
- **Known limits.**
  - **Clones need their own `init`.** A clone does not receive `.git/hooks`. Each clone runs `init` once (or the hook manager's install) after installing its dependencies. Until then nothing runs at commit, and CI is the backstop, as for any clone today.
  - **Node at commit time.** The package's `.bin/shipcraft` is a Node launcher, so the project-local install needs Node when committing.
  - **Linked worktrees share one hook folder.** That works when every worktree has its own `node_modules` at its root, which a package manager install gives.
  - **The launcher and the binary can differ.** `.bin/shipcraft` is whatever the package manager linked there. If a nested dependency carries a different version, the hooks call the root one, not necessarily the one that ran `init`.
  - **Hook managers that run from another folder.** A manager that does not run hooks from the repository root does not find the relative path; lefthook's `root:` option is one case.
