//! Item 168: a suite that ran no test, because every file or package it
//! reported failed to load, and what `ci` says of it.

use crate::config::Config;
use crate::junit::Report;
use crate::red::one_line;
use crate::refusal::{refuse, short_list, Result};
use roxmltree::Node;

/// What a failure of a file that did load starts with, in its type or its text.
const LOADED: [&str; 2] = ["AssertionError", "TypeCheckError"];

/// Point 1: the report holds a case and every one is a load failure. Each
/// `<testcase>` counts by itself, before a repeated id is merged.
pub fn ran_no_test(cases: &[Node]) -> bool {
    !cases.is_empty() && cases.iter().all(|case| load_failure(*case))
}

/// The three shapes: vitest's, pytest's and gotestsum's.
fn load_failure(case: Node) -> bool {
    let with = |tag: &'static str| case.children().filter(move |child| child.has_tag_name(tag));
    let failures: Vec<Node> = with("failure").collect();
    let name = case.attribute("name").unwrap_or("");
    let vitest = !failures.is_empty()
        && with("error").next().is_none()
        && names_its_file(case, name)
        && !failures.iter().any(|failure| says_it_loaded(*failure));
    let pytest = with("error").any(|error| error.attribute("message") == Some("collection failure"));
    let go = name == "TestMain" && !failures.is_empty() && failures.iter().all(|failure| not_built(&text_of(*failure)));
    vitest || pytest || go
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

/// Point 2: `suite-red` for these suites. `by_base`: the base's config judges
/// the range; `copied`: the suites ran on a copy of HEAD.
pub fn refusal(suites: &[String], config: &Config, by_base: bool, copied: bool) -> Result<()> {
    let keys = if config.suite.is_empty() { "`test_command`" } else { "`root` or `command`" };
    let base = if by_base {
        "; the base's .shipcraft.toml judges this range, so a change to it counts only once it is on the base"
    } else {
        ""
    };
    let copy = if copied { "; CI judged a copy of HEAD, without your uncommitted files" } else { "" };
    refuse(
        "suite-red",
        format!("there is no open cycle, and {} suite(s) ran no test at HEAD: {}", suites.len(), short_list(suites)),
        "every test file they reported failed to load or holds no test, so nothing was tested; the cause is one of those files, code they load, or the suite's root or command",
        format!("run the suite's command in its root and read the first error, then fix the file it names, or {keys} in .shipcraft.toml; a new test starts with `shipcraft red`{base}{copy}"),
    )
}

#[cfg(test)]
mod tests {
    use super::{refusal, suites};
    use crate::config::Config;
    use crate::junit::Report;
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
