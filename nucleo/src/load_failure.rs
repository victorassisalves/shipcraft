//! Item 168: a suite that ran no test, because every file or package it
//! reported failed to load, and what `ci` says of it. Item 169: jest's files
//! that did not load, which `jest-junit` reports only when asked. Item 170:
//! vitest's files that failed outside any test, which `red` refuses to lock.

use crate::config::Config;
use crate::junit::{case_id, Report};
use crate::lock::Lock;
use crate::red::{one_line, stub_hint};
use crate::refusal::{refuse, short_list, Result};
use roxmltree::Node;
use std::collections::{BTreeMap, BTreeSet};

/// What a failure of a file that did load starts with, in its type or its text.
const LOADED: [&str; 2] = ["AssertionError", "TypeCheckError"];

/// Item 169: the variable, and its value, that asks `jest-junit` to report a
/// test file that does not load, set for the suite commands of a whole-suite run.
pub const ASK_JEST: (&str, &str) = ("JEST_JUNIT_REPORT_TEST_SUITE_ERRORS", "true");

/// The `classname` `jest-junit` then gives such a file's cases.
const JEST_FILE: &str = "Test suite failed to run";

/// What `Next` ends with when the suites ran on a copy of HEAD.
pub(crate) const COPY: &str = "; CI judged a copy of HEAD, without your uncommitted files";

/// Point 1: the report holds a case and every one is a load failure. Each
/// `<testcase>` counts by itself, before a repeated id is merged.
pub fn ran_no_test(cases: &[Node]) -> bool {
    !cases.is_empty() && cases.iter().all(|case| load_failure(*case))
}

/// The four shapes: vitest's, pytest's, gotestsum's and (item 169) jest's.
fn load_failure(case: Node) -> bool {
    let with = |tag: &'static str| case.children().filter(move |child| child.has_tag_name(tag));
    let failures: Vec<Node> = with("failure").collect();
    let name = case.attribute("name").unwrap_or("");
    let vitest = vitest_file(case) && !failures.iter().any(|failure| says_it_loaded(*failure));
    let pytest = with("error").any(|error| error.attribute("message") == Some("collection failure"));
    let go = name == "TestMain" && !failures.is_empty() && failures.iter().all(|failure| not_built(&text_of(*failure)));
    vitest || pytest || go || jest_file(case)
}

/// Item 169: jest's case for a file that did not load, whose `name` is its path.
fn jest_file(case: Node) -> bool {
    case.attribute("classname") == Some(JEST_FILE)
        && case.attribute("name").is_some_and(|name| !name.is_empty())
        && case.children().any(|child| child.has_tag_name("error") || child.has_tag_name("failure"))
}

/// Item 169: the ids of the cases with jest's shape; a file has two cases, one id.
pub fn jest_files(cases: &[Node]) -> BTreeSet<String> {
    let files = cases.iter().filter(|case| jest_file(**case));
    files.map(|case| case_id(JEST_FILE, case.attribute("name").unwrap_or(""))).collect()
}

/// Vitest's case for a file that failed outside its tests, loaded or not.
fn vitest_file(case: Node) -> bool {
    let has = |tag: &str| case.children().any(|child| child.has_tag_name(tag));
    has("failure") && !has("error") && names_its_file(case, case.attribute("name").unwrap_or(""))
}

/// Item 170: the id and the `classname` of each case with that shape.
pub fn vitest_files(cases: &[Node]) -> BTreeSet<(String, String)> {
    let files = cases.iter().filter(|case| vitest_file(**case));
    files
        .map(|case| {
            let classname = case.attribute("classname").unwrap_or("");
            (case_id(classname, case.attribute("name").unwrap_or("")), classname.to_string())
        })
        .collect()
}

/// Vitest's case for a file: `classname` is the name of its `<testsuite>`,
/// and `name` is that path or its end after a `/` (a project's file).
fn names_its_file(case: Node, name: &str) -> bool {
    let path = case.attribute("classname").unwrap_or("");
    let suite = case.parent().filter(|parent| parent.has_tag_name("testsuite")).and_then(|s| s.attribute("name"));
    let ends = path.strip_suffix(name).is_some_and(|rest| rest.is_empty() || rest.ends_with('/'));
    !path.is_empty() && suite == Some(path) && !name.is_empty() && ends
}

/// A check failed outside any test: the file loaded.
fn says_it_loaded(failure: Node) -> bool {
    let (kind, text) = (failure.attribute("type").unwrap_or(""), text_of(failure));
    LOADED.iter().any(|start| kind.starts_with(start) || text.trim_start().starts_with(start))
}

/// The last line that is not blank is go's, for a package it could not build.
fn not_built(text: &str) -> bool {
    text.lines().rfind(|line| !line.trim().is_empty()).is_some_and(|line| {
        line.starts_with("FAIL\t") && (line.ends_with(" [build failed]") || line.ends_with(" [setup failed]"))
    })
}

/// All the text inside a node, CDATA included, in document order.
fn text_of(node: Node) -> String {
    node.descendants().filter(Node::is_text).filter_map(|text| text.text()).collect()
}

/// The suites that ran no test, as the refusal lists them, in the config's
/// order; `report` is the run of every suite of `config`.
pub fn suites(config: &Config, report: &Report) -> Vec<String> {
    let suites = config.suites();
    let silent = suites.iter().zip(report.ran_no_test()).filter(|(_, silent)| **silent);
    silent.map(|(suite, _)| format!("{} (root {})", one_line(suite.name()), one_line(suite.shown_root()))).collect()
}

/// The keys of `config` that say what a suite runs, as `Next` names them.
pub(crate) fn keys(config: &Config) -> &'static str {
    if config.suite.is_empty() {
        "`test_command`"
    } else {
        "`root` or `command`"
    }
}

/// Point 2: `suite-red` for these suites. `by_base`: the base's config judges
/// the range; `copied`: the suites ran on a copy of HEAD.
pub fn refusal(suites: &[String], config: &Config, by_base: bool, copied: bool) -> Result<()> {
    let keys = keys(config);
    let base = if by_base {
        "; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base"
    } else {
        ""
    };
    let copy = if copied { COPY } else { "" };
    refuse(
        "suite-red",
        format!("there is no open cycle, and {} suite(s) ran no test at HEAD: {}", suites.len(), short_list(suites)),
        "every test file they reported failed to load or holds no test, so nothing was tested; the cause is one of those files, code they load, or the suite's root or command",
        format!("run the suite's command in its root and read the first error, then fix the file it names, or {keys} in .shipcraft.toml; a new test starts with `shipcraft red`{base}{copy}"),
    )
}

/// Item 169: the `Next` of the ordinary `suite-red`, with `files` test files
/// jest could not run; `copied` as in `refusal`.
pub fn next(files: usize, copied: bool) -> String {
    let mut next = "fix the code, or open the new test cycle with `shipcraft red`".to_string();
    if files > 0 {
        let copy = if copied { COPY } else { "" };
        next += &format!("; jest could not run {files} file(s) (\"{JEST_FILE}\"): fix each, or leave it out in jest's own config (testPathIgnorePatterns){copy}");
    }
    next
}

/// Item 170: the `red` that refuses, for what its `Next` says to run.
#[derive(Clone, Copy)]
pub enum Again<'a> {
    Red,
    Replace,
    /// With HEAD's open lock, whose cases a redo cannot drop.
    Redo(&'a Lock),
}

/// Item 170, point 1: the cases of `failing` that are a file, not a test: one
/// `<testcase>` of the id has vitest's shape for a file, and its `classname`
/// is a path of `files` (what the lock is about to hold) or its end after a `/`.
fn file_cases(report: &Report, files: &BTreeMap<String, String>, failing: &[String]) -> Vec<String> {
    let locked = |name: &str| {
        files.keys().any(|path| path.strip_suffix(name).is_some_and(|rest| rest.is_empty() || rest.ends_with('/')))
    };
    failing.iter().filter(|id| report.vitest_files(id).any(locked)).cloned().collect()
}

/// Item 170, point 2: `file-failed` when `red` would lock a file case as failing.
pub fn refuse_file_cases(
    config: &Config,
    report: &Report,
    files: &BTreeMap<String, String>,
    failing: &[String],
    all: bool,
    again: Again,
) -> Result<()> {
    let cases = file_cases(report, files, failing);
    if cases.is_empty() {
        return Ok(());
    }
    let shown: Vec<String> = cases.iter().map(|id| one_line(id)).collect();
    let held = matches!(again, Again::Redo(old) if cases.iter().any(|case| old.cases.contains(case)));
    let run = match again {
        Again::Red => "run `shipcraft red` again",
        Again::Replace => "run `shipcraft red --replace --reason \"<why>\"` again",
        Again::Redo(_) if held => {
            "run `shipcraft red --replace --reason \"<why>\"`, or, if a commit after the RED changed more than Markdown, open the new RED on a new branch from the base"
        }
        Again::Redo(_) => "run `shipcraft red --redo` again",
    };
    // A redo leaves out no case of HEAD's lock, with `--all` or not.
    let all = if all && !held { "; without --all, red leaves out the files this RED did not change" } else { "" };
    refuse(
        "file-failed",
        format!("the suite failed outside any test in: {}", short_list(&shown)),
        "vitest reports a test file as a case only while the file fails outside its tests (an import, a syntax error, no test, a hook or an assertion at its top level), so a lock on it could never close",
        format!(
            "read the file's error in the suite's output and fix its cause: for a missing module, {}; move an assertion or a hook at the file's top level into a test; rename a test that has its file's path as its name; then {run}{all}",
            stub_hint(config)
        ),
    )
}

#[cfg(test)]
mod tests {
    use super::{file_cases, next, refusal, refuse_file_cases, suites, Again};
    use crate::config::Config;
    use crate::junit::Report;
    use crate::lock::{Fix, Kind, Lock};
    use crate::refusal::Stop;

    const VITEST: &str = r#"<testcase classname="test/a.test.ts" name="test/a.test.ts" time="0"><failure message="Failed to load url ./x" type="Error">Error: Failed to load url ./x</failure></testcase>"#;

    fn parsed(name: &str, cases: &str) -> Report {
        let xml = format!(r#"<testsuites><testsuite name="{name}">{cases}</testsuite></testsuites>"#);
        Report::parse(&xml).unwrap()
    }

    /// Whether a suite with these cases, in `test/a.test.ts`'s testsuite, ran no test.
    fn silent(cases: &str) -> bool {
        parsed("test/a.test.ts", cases).ran_no_test() == [true]
    }

    fn vitest(failures: &str) -> String {
        format!(r#"<testcase classname="test/a.test.ts" name="test/a.test.ts">{failures}</testcase>"#)
    }

    fn go(text: &str) -> String {
        format!(
            r#"<testcase classname="" name="TestMain"><failure message="Failed" type="">{text}</failure></testcase>"#
        )
    }

    #[test]
    fn a_vitest_file_that_did_not_load() {
        assert!(silent(VITEST));
        assert!(silent(&vitest("<failure/>")));
        // A project's file, from the root.
        let project = |name: &str| {
            let case =
                format!(r#"<testcase classname="packages/a/test/a.test.ts" name="{name}"><failure/></testcase>"#);
            parsed("packages/a/test/a.test.ts", &case).ran_no_test() == [true]
        };
        assert!(project("test/a.test.ts"));
        assert!(project("a.test.ts"));
        assert!(!project("st/a.test.ts"));
        assert!(!project("/a.test.ts"));
        assert!(!project(""));
        assert!(!project("a &gt; x"));
    }

    #[test]
    fn a_case_that_is_not_its_testsuites_file_is_a_test() {
        assert_eq!(parsed("other", VITEST).ran_no_test(), [false]);
        assert_eq!(parsed("", r#"<testcase name="x"><failure/></testcase>"#).ran_no_test(), [false]);
        assert_eq!(parsed("", r#"<testcase classname="" name=""><failure/></testcase>"#).ran_no_test(), [false]);
        // Its parent is the testsuite, not one further up.
        let nested = Report::parse(&format!(
            r#"<testsuite name="test/a.test.ts"><testsuite name="in">{VITEST}</testsuite></testsuite>"#
        ));
        assert_eq!(nested.unwrap().ran_no_test(), [false]);
    }

    #[test]
    fn a_check_outside_any_test_is_a_file_that_loaded() {
        for failure in [
            r#"<failure type="AssertionError">x</failure>"#,
            r#"<failure type="TypeCheckError"/>"#,
            r#"<failure type="AssertionError [ERR_ASSERTION]"/>"#,
            "<failure>TypeCheckError: x</failure>",
            "<failure>\n \u{a0}AssertionError: x</failure>",
            "<failure><![CDATA[Assertion]]>Error: x</failure>",
            r#"<failure type="Error"/><failure type="AssertionError"/>"#,
        ] {
            assert!(!silent(&vitest(failure)), "{failure}");
        }
        for failure in [
            r#"<failure type="Error">Error: AssertionError</failure>"#,
            r#"<failure message="AssertionError"/>"#,
            r#"<failure type=" AssertionError"/>"#,
        ] {
            assert!(silent(&vitest(failure)), "{failure}");
        }
        assert!(!silent(&vitest("<failure/><error/>")));
        assert!(!silent(&vitest("<error/>")));
    }

    #[test]
    fn a_pytest_module_that_did_not_import() {
        let pytest = |classname: &str, message: &str| {
            silent(&format!(
                r#"<testcase classname="{classname}" name="tests.test_b"><error message="{message}">E</error></testcase>"#
            ))
        };
        assert!(pytest("", "collection failure"));
        assert!(pytest("pk", "collection failure"));
        assert!(!pytest("", "failed on setup with &quot;x&quot;"));
        assert!(!pytest("", "collection failure "));
        assert!(!silent(r#"<testcase name="t"><failure message="collection failure"/></testcase>"#));
    }

    #[test]
    fn a_go_package_that_did_not_build() {
        for text in [
            "FAIL&#x9;ex.com/m/a [build failed]&#xA;",
            "# ex.com/m/a\nx_test.go:3:1: no\nFAIL\tex.com/m/a [setup failed]\n\n \u{a0}\n",
            "FAIL\tex.com/m/a [build failed]&#xD;\n",
            "<![CDATA[FAIL\tex.com/m/a]]> [build failed]",
        ] {
            assert!(silent(&go(text)), "{text}");
        }
        assert!(silent(&go("FAIL\tm [build failed]").replace(r#"classname="""#, r#"classname=".""#)));
        for text in [
            "",
            "FAIL\tex.com/m/a [build failed]\nFAIL\tex.com/m/a\t0.140s\n",
            "FAIL ex.com/m/a [build failed]",
            " FAIL\tex.com/m/a [build failed]",
            "FAIL\tex.com/m/a [build failed] ",
            "FAIL\tex.com/m/a[build failed]",
            "FAIL\tex.com/m/a [build failed]&#xD;",
        ] {
            assert!(!silent(&go(text)), "{text}");
        }
        assert!(!silent(&go("FAIL\tm [build failed]").replace("TestMain", "TestOther")));
        let twice = go("FAIL\tm [build failed]").replace("</testcase>", "<failure>x</failure></testcase>");
        assert!(!silent(&twice));
    }

    const JEST: &str = r#"<testcase classname="Test suite failed to run" name="test/bad.test.js" time="0"><error>Cannot find module</error></testcase><testcase classname="Test suite failed to run" name="test/bad.test.js" time="0"><failure>Cannot find module</failure></testcase>"#;

    fn jest(classname: &str, name: &str, inside: &str) -> String {
        format!(r#"<testcase classname="{classname}" name="{name}">{inside}</testcase>"#)
    }

    #[test]
    fn a_jest_file_that_did_not_load() {
        const CLASS: &str = "Test suite failed to run";
        assert!(silent(JEST));
        assert_eq!(parsed("", JEST).jest_files(), 1);
        for inside in ["<error/>", "<failure/>", r#"<failure type="AssertionError">x</failure>"#, "<skipped/><error/>"]
        {
            let case = jest(CLASS, "a.test.js", inside);
            assert!(silent(&case), "{case}");
            assert_eq!(parsed("", &case).jest_files(), 1, "{case}");
        }
        for case in [
            jest("Test suite failed to run ", "a.test.js", "<error/>"),
            jest("test suite failed to run", "a.test.js", "<error/>"),
            jest("", "Test suite failed to run::a.test.js", "<error/>"),
            jest(CLASS, "", "<error/>"),
            jest(CLASS, "a.test.js", ""),
            jest(CLASS, "a.test.js", "<skipped/>"),
            jest(CLASS, "a.test.js", "<system-out><error/></system-out>"),
            r#"<testcase classname="Test suite failed to run"><error/></testcase>"#.to_string(),
        ] {
            assert!(!silent(&case), "{case}");
            assert_eq!(parsed("", &case).jest_files(), 0, "{case}");
        }
    }

    #[test]
    fn jest_files_count_once_per_suite_and_beside_other_cases() {
        let ok = r#"<testcase classname="test/ok.test.js" name="adds"/>"#;
        let red = r#"<testcase classname="test/ok.test.js" name="subs"><failure/></testcase>"#;
        let mixed = format!("{ok}{red}{JEST}{}", JEST.replace("bad", "worse"));
        assert!(!silent(&mixed));
        // The same path in two suites is two files.
        let mut all = Report::empty();
        all.absorb("web", parsed("", &mixed));
        all.absorb("api", parsed("", &format!("{ok}{JEST}")));
        assert_eq!(all.jest_files(), 3);
        assert_eq!(all.not_green().len(), 4);
        let kept = all.only(&["api:Test suite failed to run::test/bad.test.js".to_string()].into());
        assert_eq!(kept.jest_files(), 1);
    }

    #[test]
    fn next_names_the_files_jest_could_not_run() {
        const TODAY: &str = "fix the code, or open the new test cycle with `shipcraft red`";
        assert_eq!(next(0, false), TODAY);
        assert_eq!(next(0, true), TODAY);
        let files = r#"; jest could not run 2 file(s) ("Test suite failed to run"): fix each, or leave it out in jest's own config (testPathIgnorePatterns)"#;
        assert_eq!(next(2, false), format!("{TODAY}{files}"));
        assert_eq!(next(2, true), format!("{TODAY}{files}; CI judged a copy of HEAD, without your uncommitted files"));
    }

    #[test]
    fn one_other_case_is_enough_and_an_empty_report_is_not_one() {
        assert!(!silent(""));
        assert!(silent(&format!("{VITEST}{}", go("FAIL\tm [build failed]"))));
        for other in [
            r#"<testcase classname="t" name="ok"/>"#,
            r#"<testcase classname="t" name="skip"><skipped/></testcase>"#,
            r#"<testcase classname="t" name="bad"><failure/></testcase>"#,
            r#"<testcase classname="t" name="setup"><error message="failed on setup"/></testcase>"#,
            // The same id, whose merged outcome is still a failure.
            r#"<testcase classname="test/a.test.ts" name="test/a.test.ts"/>"#,
        ] {
            assert!(!silent(&format!("{VITEST}{other}")), "{other}");
            assert!(!silent(&format!("{other}{VITEST}")), "{other}");
        }
    }

    /// What the lock is about to hold: these paths.
    fn locked(paths: &[&str]) -> std::collections::BTreeMap<String, String> {
        paths.iter().map(|path| (path.to_string(), String::new())).collect()
    }

    /// The file cases among every failing case of the report.
    fn files_of(report: &Report, paths: &[&str]) -> Vec<String> {
        file_cases(report, &locked(paths), &report.cases_with(crate::junit::Outcome::Failed))
    }

    #[test]
    fn a_file_case_names_a_locked_file() {
        const ID: &str = "test/a.test.ts::test/a.test.ts";
        let named = |name: &str, paths: &[&str]| files_of(&parsed(name, VITEST), paths);
        assert_eq!(named("test/a.test.ts", &["test/a.test.ts"]), [ID]);
        assert_eq!(named("test/a.test.ts", &["apps/web/test/a.test.ts", "z"]), [ID]);
        assert!(named("other", &["test/a.test.ts"]).is_empty());
        for path in ["mytest/a.test.ts", "test/a.test.tsx", "Test/a.test.ts", "a.test.ts"] {
            assert!(named("test/a.test.ts", &[path]).is_empty(), "{path}");
        }
        // The failure's type and text do not count, unlike item 168's shape.
        let top = parsed("test/a.test.ts", &vitest(r#"<failure type="AssertionError">x</failure>"#));
        assert_eq!(files_of(&top, &["test/a.test.ts"]), [ID]);
        assert_eq!(top.ran_no_test(), [false]);
        // A crate with a root test of its name.
        let nextest = parsed("adder", r#"<testcase classname="adder" name="adder"><failure/></testcase>"#);
        assert!(files_of(&nextest, &["tests/adder.rs"]).is_empty());
        // A project's file, whose name is the end of its classname.
        let project = |name: &str| {
            let case = format!(r#"<testcase classname="packages/a/t/a.js" name="{name}"><failure/></testcase>"#);
            files_of(&parsed("packages/a/t/a.js", &case), &["packages/a/t/a.js"]).len()
        };
        assert_eq!((project("t/a.js"), project("/a.js"), project("neu"), project("")), (1, 0, 0, 0));
    }

    #[test]
    fn a_file_case_is_a_failed_id_that_red_would_lock() {
        let paths = &["test/a.test.ts"];
        // The same id also passes; its worst outcome is the failure.
        let twice = parsed("test/a.test.ts", &format!("{VITEST}{}", vitest("")));
        assert_eq!(files_of(&twice, paths).len(), 1);
        let error = parsed("test/a.test.ts", &format!("{VITEST}{}", vitest("<error/>")));
        assert!(files_of(&error, paths).is_empty());
        assert!(files_of(&parsed("test/a.test.ts", &vitest("<failure/><error/>")), paths).is_empty());
        // Item 81 left it out.
        assert!(file_cases(&twice, &locked(paths), &["t::other".to_string()]).is_empty());
        // The suite's prefix, and the narrowed run's reduction.
        let mut all = Report::empty();
        all.absorb("web", parsed("test/a.test.ts", VITEST));
        all.absorb("api", parsed("test/a.test.ts", VITEST));
        const API: &str = "api:test/a.test.ts::test/a.test.ts";
        assert_eq!(files_of(&all, paths), [API, "web:test/a.test.ts::test/a.test.ts"]);
        assert_eq!(files_of(&all.only(&[API.to_string()].into()), paths), [API]);
    }

    /// The refusal for a report of these files, each failing outside its tests.
    fn file_failed(files: &[&str], all: bool, again: Again) -> String {
        let mut report = Report::empty();
        for file in files {
            let case = format!(r#"<testcase classname="{file}" name="{file}"><failure/></testcase>"#);
            report.absorb("", parsed(file, &case));
        }
        let failing = report.cases_with(crate::junit::Outcome::Failed);
        let config = Config::parse("lang = \"node\"\ntest_command = \"c {junit}\"").unwrap();
        match refuse_file_cases(&config, &report, &locked(files), &failing, all, again) {
            Err(Stop::Refused(r)) => {
                assert_eq!(r.code, "file-failed");
                r.to_string()
            }
            _ => panic!("not a refusal"),
        }
    }

    #[test]
    fn file_failed_prints_three_lines() {
        assert_eq!(
            file_failed(&["b.js"], false, Again::Red),
            "shipcraft refused: the suite failed outside any test in: b.js::b.js\n\
             Why: vitest reports a test file as a case only while the file fails outside its tests (an import, a syntax error, no test, a hook or an assertion at its top level), so a lock on it could never close\n\
             Next: read the file's error in the suite's output and fix its cause: for a missing module, create the stub: export the function with the right signature and body `throw new Error(\"not implemented\")`; move an assertion or a hook at the file's top level into a test; rename a test that has its file's path as its name; then run `shipcraft red` again"
        );
        let cut = file_failed(&["d.js", "b.js", "a.js", "c.js"], false, Again::Red);
        assert!(cut.contains(" in: a.js::a.js, b.js::b.js, c.js::c.js and 1 more\n"), "{cut}");
    }

    #[test]
    fn file_failed_says_which_red_to_run() {
        let fix = Fix { kind: Kind::Feature, reported_at: None, fixes_release: None };
        let holding = |cases: &[&str]| {
            let cases: Vec<String> = cases.iter().map(|case| case.to_string()).collect();
            Lock::open(locked(&[]), cases.clone(), cases, Vec::new(), fix.clone())
        };
        const ALL: &str = "; without --all, red leaves out the files this RED did not change";
        const HELD: &str = "; then run `shipcraft red --replace --reason \"<why>\"`, or, if a commit after the RED changed more than Markdown, open the new RED on a new branch from the base";
        // Held by HEAD's lock, though cut from the printed list.
        let (held, other) = (holding(&["d.js::d.js"]), holding(&["a.js::neu"]));
        for (again, end) in [
            (Again::Red, "; then run `shipcraft red` again"),
            (Again::Replace, "; then run `shipcraft red --replace --reason \"<why>\"` again"),
            (Again::Redo(&other), "; then run `shipcraft red --redo` again"),
            (Again::Redo(&held), HELD),
        ] {
            let printed = |all: bool| file_failed(&["a.js", "b.js", "c.js", "d.js"], all, again);
            assert!(printed(false).ends_with(end), "{}", printed(false));
            let all = if end == HELD { "" } else { ALL };
            assert!(printed(true).ends_with(&format!("{end}{all}")), "{}", printed(true));
        }
    }

    /// The list for these `[[suite]]` tables, each with whether it ran no test.
    fn listed(tables: &[(&str, bool)]) -> Vec<String> {
        let mut text = String::new();
        let mut all = Report::empty();
        for (table, silent) in tables {
            text += &format!("[[suite]]\ncommand = \"c {{junit}}\"\n{table}\n");
            all.absorb("", parsed("test/a.test.ts", if *silent { VITEST } else { "" }));
        }
        suites(&Config::parse(&text).unwrap(), &all)
    }

    #[test]
    fn the_list_names_each_suite_and_its_root_in_the_configs_order() {
        let web = ("name = \"web\"\nroot = \"apps/web\"", true);
        let api = ("name = \"api\"", true);
        assert_eq!(listed(&[web, ("name = \"ok\"", false), api]), ["web (root apps/web)", "api (root .)"]);
        assert_eq!(listed(&[("root = \"pkg/a\"", true)]), ["pkg/a (root pkg/a)"]);
        assert_eq!(listed(&[("name = \"a\\tb\u{2028}é\"", true)]), ["a\\tb\\u{2028}é (root .)"]);
        assert_eq!(listed(&[("root = \"a\\tb\"", true)]), ["a\\tb (root a\\tb)"]);

        let top = Config::parse("test_command = \"c {junit}\"").unwrap();
        let mut all = Report::empty();
        all.absorb("", parsed("test/a.test.ts", VITEST));
        assert_eq!(suites(&top, &all), [". (root .)"]);
    }

    fn printed(suites: &[&str], config: &str, by_base: bool, copied: bool) -> String {
        let suites: Vec<String> = suites.iter().map(|s| s.to_string()).collect();
        match refusal(&suites, &Config::parse(config).unwrap(), by_base, copied) {
            Err(Stop::Refused(r)) => {
                assert_eq!(r.code, "suite-red");
                r.to_string()
            }
            _ => panic!("not a refusal"),
        }
    }

    const TABLES: &str = "[[suite]]\ncommand = \"c {junit}\"\n";
    const TOP: &str = "test_command = \"c {junit}\"\n";

    #[test]
    fn the_three_lines() {
        assert_eq!(
            printed(&["a (root .)"], TABLES, false, false),
            "shipcraft refused: there is no open cycle, and 1 suite(s) ran no test at HEAD: a (root .)\n\
             Why: every test file they reported failed to load or holds no test, so nothing was tested; the cause is one of those files, code they load, or the suite's root or command\n\
             Next: run the suite's command in its root and read the first error, then fix the file it names, or `root` or `command` in .shipcraft.toml; a new test starts with `shipcraft red`"
        );
        let three = printed(&["a", "b", "c"], TABLES, false, false);
        assert!(three.contains("and 3 suite(s) ran no test at HEAD: a, b, c\n"), "{three}");
        let four = printed(&["a", "b", "c", "d"], TABLES, false, false);
        assert!(four.contains("and 4 suite(s) ran no test at HEAD: a, b, c and 1 more\n"), "{four}");
    }

    #[test]
    fn next_says_the_keys_the_base_and_the_copy() {
        const BASE: &str =
            "; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base";
        const COPY: &str = "; CI judged a copy of HEAD, without your uncommitted files";
        for (config, keys) in [(TABLES, "`root` or `command`"), (TOP, "`test_command`")] {
            for (by_base, copied) in [(false, false), (true, false), (false, true), (true, true)] {
                let text = printed(&["a"], config, by_base, copied);
                let (base, copy) = (if by_base { BASE } else { "" }, if copied { COPY } else { "" });
                let end = format!(", or {keys} in .shipcraft.toml; a new test starts with `shipcraft red`{base}{copy}");
                assert!(text.ends_with(&end), "{text}");
            }
        }
    }
}
