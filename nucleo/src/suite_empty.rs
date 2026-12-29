//! Item 171: a suite whose report holds no case though HEAD has test files of
//! it, which `ci` refuses unless the range itself changes that suite.

use crate::config::{Config, Suite};
use crate::git::{Repo, Snapshot};
use crate::junit::Report;
use crate::load_failure::{keys, COPY};
use crate::red::{one_line, test_named};
use crate::refusal::{refuse, short_list, Result, Stop};

/// The folders whose files support tests and are none (`init`'s globs).
const SUPPORT: [&str; 3] = ["testdata", "fixtures", "helpers"];

/// The range `ci` judges.
pub struct Range<'a> {
    pub base: &'a str,
    pub head: &'a str,
    /// The base's config judges the range.
    pub by_base: bool,
    /// The suites of HEAD's config; none when HEAD has no config.
    pub at_head: &'a [Suite],
    /// The suites ran on a copy of HEAD.
    pub copied: bool,
}

/// Point 2, for a green `report` of every suite of `config` with no cycle open
/// at HEAD; point 3's warning when the range changes every such suite.
pub fn judge(repo: &Repo, config: &Config, report: &Report, range: &Range) -> Result<()> {
    if !report.no_case().contains(&true) {
        return Ok(());
    }
    let files = test_files(&repo.run(&["ls-tree", "-r", "-z", range.head])?);
    let suites = config.suites();
    let empty = empty(&suites, report.no_case(), &files);
    let mut changed = Vec::new();
    // Read only when HEAD's config lacks one of these suites.
    if range.by_base && empty.iter().any(|(suite, _)| !holds(range.at_head, suite)) {
        changed = at_merge_base(repo, range)?;
        changed.retain(|suite| !holds(range.at_head, suite));
    }
    let (let_through, refused): (Vec<_>, Vec<_>) = empty.into_iter().partition(|(suite, _)| holds(&changed, suite));
    if !refused.is_empty() {
        return refusal(&listed(&refused), config, range.by_base, range.copied);
    }
    if !let_through.is_empty() {
        println!("{}", warning(&listed(&let_through)));
    }
    Ok(())
}

/// The test files of a `git ls-tree -r -z`, in byte order: regular files with a
/// test's name (item 59) in no support folder. A path that is not UTF-8 is none.
fn test_files(listing: &[u8]) -> Vec<String> {
    let regular = |entry: &str| {
        let (meta, path) = entry.split_once('\t')?;
        (meta.starts_with("100644 ") || meta.starts_with("100755 ")).then(|| path.to_string())
    };
    let entries = listing.split(|b| *b == 0).filter_map(|entry| std::str::from_utf8(entry).ok());
    let mut files: Vec<String> = entries.filter_map(regular).filter(|p| test_named(p) && !in_support(p)).collect();
    files.sort();
    files
}

fn in_support(path: &str) -> bool {
    path.rsplit('/').skip(1).any(|folder| SUPPORT.contains(&folder))
}

/// Point 1: each suite with no case in its report (`no_case`, in the config's
/// order) and its first test file that no suite with a case answers for.
fn empty<'a>(suites: &'a [Suite], no_case: &[bool], files: &'a [String]) -> Vec<(&'a Suite, &'a str)> {
    let judged = || suites.iter().zip(no_case);
    let answered = |path: &str| judged().any(|(suite, none)| !none && suite.matches(path));
    judged()
        .filter(|(_, none)| **none)
        .filter_map(|(suite, _)| {
            let first = files.iter().find(|path| suite.matches(path) && !answered(path))?;
            Some((suite, first.as_str()))
        })
        .collect()
}

/// Point 3: whether `suites` has this one: the same name, root, command and globs.
fn holds(suites: &[Suite], suite: &Suite) -> bool {
    let key = |s: &Suite| (s.nome.clone(), s.raiz.clone(), s.comando.clone(), s.globs.clone());
    suites.iter().any(|other| key(other) == key(suite))
}

/// The suites of the config at the merge base; none without a merge base, or
/// without a config there that `ci` accepts.
fn at_merge_base(repo: &Repo, range: &Range) -> Result<Vec<Suite>> {
    let Some(commit) = repo.merge_base(range.base, range.head)? else { return Ok(Vec::new()) };
    match Config::at(repo, &Snapshot::Commit(commit)) {
        Ok(config) => Ok(config.map_or_else(Vec::new, |config| config.suites())),
        Err(Stop::Refused(_)) => Ok(Vec::new()),
        Err(failed) => Err(failed),
    }
}

fn listed(suites: &[(&Suite, &str)]) -> Vec<String> {
    let shown = |(suite, file): &(&Suite, &str)| {
        format!("{} (root {}, {})", one_line(suite.name()), one_line(suite.shown_root()), one_line(file))
    };
    suites.iter().map(shown).collect()
}

fn refusal(suites: &[String], config: &Config, by_base: bool, copied: bool) -> Result<()> {
    let globs = if config.suite.is_empty() { "`test_globs`" } else { "its `globs`" };
    let base = if by_base { "; a change to this suite in .shipcraft.toml can go in this range" } else { "" };
    let copy = if copied { COPY } else { "" };
    refuse(
        "suite-empty",
        format!("{} suite(s) have test files and reported no test at HEAD: {}", suites.len(), short_list(suites)),
        "the runner found, selected or built none of those files, or a later run in the same command overwrote the report, so nothing shows they were tested",
        format!("run the suite's command in its root and see why it reports no test: the runner's own config (vitest's include, pytest's testpaths, python_files or markers, Go's build tags), or {} in .shipcraft.toml; if CI should not run those files, narrow {globs} to the files this suite runs{base}{copy}", keys(config)),
    )
}

fn warning(suites: &[String]) -> String {
    format!(
        "shipcraft: warning: {} suite(s) have test files and reported no test at HEAD: {}; not refused, since this range changes or removes them in .shipcraft.toml, which CI judges by the base's",
        suites.len(),
        short_list(suites)
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn suites(text: &str) -> Vec<Suite> {
        Config::parse(text).unwrap().suites()
    }

    fn table(name: &str, root: &str, glob: &str) -> String {
        format!("[[suite]]\nname = \"{name}\"\nroot = \"{root}\"\ncommand = \"c {{junit}}\"\nglobs = [\"{glob}\"]\n")
    }

    fn paths(list: &[&str]) -> Vec<String> {
        list.iter().map(|path| path.to_string()).collect()
    }

    #[test]
    fn the_test_files_of_a_listing() {
        let mut listing = Vec::new();
        for (mode, path) in [
            ("100644", "z/b_test.go"),
            ("100755", "z/a.spec.tsx"),
            ("100644", "Z/test_a.py"),
            ("120000", "a/test_link.py"),
            ("160000", "a/test_sub.py"),
            ("100644", "conftest.py"),
            ("100644", "vitest.config.ts"),
            ("100644", "tests/a.rs"),
            ("100644", "testdata/x_test.go"),
            ("100644", "a/fixtures/b/test_x.py"),
            ("100644", "a/helpers/x.test.js"),
            // Not a support folder: another case, a longer name, a file's name.
            ("100644", "a/Helpers/x.test.js"),
            ("100644", "a/fixtures2/x.test.js"),
        ] {
            listing.extend(format!("{mode} blob 0123\t{path}\0").bytes());
        }
        listing.extend(b"100644 blob 0123\ttest_\xff.py\0");
        assert_eq!(
            test_files(&listing),
            ["Z/test_a.py", "a/Helpers/x.test.js", "a/fixtures2/x.test.js", "z/a.spec.tsx", "z/b_test.go"]
        );
        assert!(test_files(b"").is_empty());
    }

    #[test]
    fn a_suite_with_a_case_answers_for_the_files_it_matches() {
        let both = suites(&(table("root", ".", "**/*_test.go") + &table("web", "web", "**/*_test.go")));
        let found = |no_case: &[bool], files: &[&str]| listed(&empty(&both, no_case, &paths(files)));
        let nested = &["web/a_test.go", "web/b_test.go"];
        assert!(found(&[true, false], nested).is_empty());
        assert!(found(&[false, false], nested).is_empty());
        assert!(found(&[false, true], nested).is_empty());
        assert_eq!(found(&[true, true], nested), ["root (root ., web/a_test.go)", "web (root web, web/a_test.go)"]);
        assert_eq!(found(&[true, false], &["web/a_test.go", "z_test.go"]), ["root (root ., z_test.go)"]);
        assert!(found(&[true, true], &[]).is_empty());
    }

    #[test]
    fn the_list_escapes_a_path() {
        let top = suites("test_command = \"c {junit}\"\ntest_globs = [\"**\"]\n");
        assert_eq!(listed(&empty(&top, &[true], &paths(&["a\tb_test.go"]))), [". (root ., a\\tb_test.go)"]);
    }

    #[test]
    fn the_same_suite_has_the_same_name_root_command_and_globs() {
        let one = suites(&table("a", "web", "t/*.test.js"));
        let same = |text: &str| holds(&suites(text), &one[0]);
        assert!(same(&table("a", "./web//", "./t//*.test.js")), "a respelled root and glob");
        assert!(same(&(table("b", "x", "y") + &table("a", "web", "t/*.test.js") + "check = \"true\"\n")));
        for (name, root, glob) in [("b", "web", "t/*.test.js"), ("a", ".", "t/*.test.js"), ("a", "web", "t/a.test.js")]
        {
            assert!(!same(&table(name, root, glob)), "{name} {root} {glob}");
        }
        assert!(!same(&table("a", "web", "t/*.test.js").replace("c {junit}", "d {junit}")));
        assert!(!holds(&[], &one[0]));
        // The top-level form is a suite without a name at the root.
        let top = suites("test_command = \"c {junit}\"\ntest_globs = [\"a\", \"b\"]\n");
        assert!(holds(&suites("[[suite]]\ncommand = \"c {junit}\"\nglobs = [\"a\", \"b\"]\n"), &top[0]));
        assert!(!holds(&suites("test_command = \"c {junit}\"\ntest_globs = [\"b\", \"a\"]\n"), &top[0]));
    }

    #[test]
    fn the_three_lines() {
        let printed = |config: &str, by_base: bool, copied: bool| match refusal(
            &paths(&["a", "b", "c", "d"]),
            &Config::parse(config).unwrap(),
            by_base,
            copied,
        ) {
            Err(Stop::Refused(r)) => {
                assert_eq!(r.code, "suite-empty");
                r.to_string()
            }
            _ => panic!("not a refusal"),
        };
        const TOP: &str = "test_command = \"c {junit}\"\n";
        assert_eq!(
            printed(TOP, false, false),
            "shipcraft refused: 4 suite(s) have test files and reported no test at HEAD: a, b, c and 1 more\n\
             Why: the runner found, selected or built none of those files, or a later run in the same command overwrote the report, so nothing shows they were tested\n\
             Next: run the suite's command in its root and see why it reports no test: the runner's own config (vitest's include, pytest's testpaths, python_files or markers, Go's build tags), or `test_command` in .shipcraft.toml; if CI should not run those files, narrow `test_globs` to the files this suite runs"
        );
        let tables = printed(&table("a", ".", "x"), true, true);
        assert!(
            tables.ends_with(", or `root` or `command` in .shipcraft.toml; if CI should not run those files, narrow its `globs` to the files this suite runs; a change to this suite in .shipcraft.toml can go in this range; CI judged a copy of HEAD, without your uncommitted files"),
            "{tables}"
        );
    }

    #[test]
    fn the_warning() {
        assert_eq!(
            warning(&paths(&["a (root ., t/test_a.py)"])),
            "shipcraft: warning: 1 suite(s) have test files and reported no test at HEAD: a (root ., t/test_a.py); not refused, since this range changes or removes them in .shipcraft.toml, which CI judges by the base's"
        );
    }
}
