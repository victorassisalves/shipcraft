use super::*;

fn entry(file: &str) -> Entry {
    Entry { file: PathBuf::from(file), text: file.to_string(), name: String::new() }
}

fn said(cases: &str) -> Said {
    let (a, b) = (entry("/r/p/api/src/a.test.ts"), entry("/r/p/api/src/b.test.ts"));
    classify(Some(&format!("<testsuites><testsuite>{cases}</testsuite></testsuites>")), &[&a, &b])
}

fn unknown() -> Said {
    Said::Unknown("why".to_string())
}

#[test]
fn the_table_settles_each_pair() {
    let never = || -> Said { panic!("the root step settles it") };
    let said = |s| Step::Said(s);
    let not_tried = || Verdict::NotTried("why".to_string());
    assert_eq!(decide(said(Said::Green), never), Verdict::Converts { own_vite: false });
    assert_eq!(decide(said(unknown()), never), not_tried());
    assert_eq!(decide(said(Said::Red), || Said::Green), Verdict::Keeps);
    for inside in [Said::Red, Said::NoTest, unknown()] {
        assert_eq!(decide(said(Said::Red), || inside), Verdict::Converts { own_vite: false });
    }
    for step in [|| Step::Barred, || Step::Said(Said::NoTest)] {
        assert_eq!(decide(step(), || Said::Green), Verdict::Keeps);
        assert_eq!(decide(step(), || Said::Red), Verdict::Keeps);
        assert_eq!(decide(step(), || Said::NoTest), Verdict::RunsNoTest);
        assert_eq!(decide(step(), unknown), not_tried());
    }
}

#[test]
fn a_file_that_did_not_load_is_not_a_test() {
    let failed = |classname: &str, name: &str| {
        said(&format!(r#"<testcase classname="{classname}" name="{name}"><failure/></testcase>"#))
    };
    for name in ["src/a.test.ts", "p/api/src/b.test.ts", "a.test.ts", "/r/p/api/src/a.test.ts"] {
        assert_eq!(failed(name, name), Said::NoTest, "{name}");
        // A `classnameTemplate` changes the classname only.
        assert_eq!(failed("unit", name), Said::NoTest, "{name}");
    }
    for name in ["test.ts", "c.test.ts", "x/src/a.test.ts", "adds", ""] {
        assert_eq!(failed("src/a.test.ts", name), Said::Red, "{name}");
    }
    assert_eq!(failed("vitest unhandled errors", "Error: late"), Said::NoTest);
}

#[test]
fn a_test_beside_a_load_failure_is_red() {
    let load = r#"<testcase classname="src/a.test.ts" name="src/a.test.ts"><failure/></testcase>"#;
    let pass = r#"<testcase classname="src/b.test.ts" name="adds"/>"#;
    let skip = r#"<testcase classname="src/b.test.ts" name="later"><skipped/></testcase>"#;
    assert_eq!(said(&format!("{load}{pass}")), Said::Red);
    assert_eq!(said(&format!("{load}{skip}")), Said::NoTest);
    assert_eq!(said(&format!("{pass}{skip}")), Said::Green);
    assert_eq!(said(skip), Said::Green);
}

#[test]
fn a_group_failure_and_an_empty_report_hold_no_test() {
    let group = r#"<testcase classname="src/a.test.ts" name="block"><failure/></testcase>
        <testcase classname="src/a.test.ts" name="block &gt; one"><skipped/></testcase>"#;
    assert_eq!(said(group), Said::NoTest);
    assert_eq!(said(""), Said::NoTest);
    assert_eq!(classify(Some("<other/>"), &[]), Said::NoTest);
    assert_eq!(classify(None, &[]), Said::NoTest);
}

#[test]
fn the_sample_is_the_first_three_files_once_each() {
    let alias = Entry { text: "/r/a-alias.ts".to_string(), ..entry("/r/z.ts") };
    let all = [entry("/r/z.ts"), entry("/r/c.ts"), alias, entry("/r/B.ts"), entry("/r/d.ts")];
    let mine: Vec<&Entry> = all.iter().collect();
    let texts: Vec<&str> = sample(Path::new("/r"), &mine).iter().map(|e| e.text.as_str()).collect();
    assert_eq!(texts, ["/r/B.ts", "/r/a-alias.ts", "/r/c.ts"]);
    assert_eq!(sample(Path::new("/r"), &mine[..1]).len(), 1);
}

#[test]
fn a_file_whose_path_another_contains_is_left_out_of_the_sample() {
    let texts = |files: &[&str]| {
        let all: Vec<Entry> = files.iter().map(|f| entry(&format!("/r/p/{f}"))).collect();
        let sampled = sample(Path::new("/r/p"), &all.iter().collect::<Vec<_>>());
        sampled.iter().map(|e| e.text["/r/p/".len()..].to_string()).collect::<Vec<_>>()
    };
    assert_eq!(texts(&["a.test.ts", "a.test.tsx", "b.test.ts", "b.test.tsx"]), ["a.test.tsx", "b.test.tsx"]);
    assert_eq!(texts(&["src/b.test.ts", "lib/src/B.test.ts"]), ["lib/src/B.test.ts"]);
    // The ones left out do not count towards the three.
    assert_eq!(texts(&["a.ts", "a.tsx", "b.ts", "c.ts", "d.ts"]), ["a.tsx", "b.ts", "c.ts"]);
    // Only the path from the suite's folder counts, and equal but for case is not longer.
    assert_eq!(texts(&["p/x.ts", "x.test.ts"]), ["p/x.ts", "x.test.ts"]);
    assert_eq!(texts(&["A.ts", "a.ts"]), ["A.ts", "a.ts"]);
}

#[test]
fn a_folder_is_barred_by_its_characters_or_another_runner() {
    for dir in ["p/a[b]", "p/a!", "p/a\n", "packages/pytest-reporter", "p/gotestsum", "p/go test", "jest/api"] {
        assert!(barred(dir), "{dir}");
    }
    for dir in ["packages/api", "p/a space", "p/it's", "p/go-test", "p/Jest"] {
        assert!(!barred(dir), "{dir}");
    }
    assert_eq!(run_arg("packages/api"), "./packages/api/");
    assert_eq!(run_arg("p/a space"), "'./p/a space/'");
}

#[test]
fn an_own_vite_config_is_tried_inside_first() {
    let never = || -> Step { panic!("the try inside settles it") };
    let not_tried = || Verdict::NotTried("why".to_string());
    assert_eq!(decide_own_vite(Said::Green, never), Verdict::Keeps);
    assert_eq!(decide_own_vite(Said::Red, never), Verdict::Keeps);
    assert_eq!(decide_own_vite(unknown(), never), not_tried());
    assert_eq!(decide_own_vite(Said::NoTest, || Step::Said(Said::Green)), Verdict::Converts { own_vite: true });
    for step in [Step::Said(Said::Red), Step::Said(Said::NoTest), Step::Barred] {
        assert_eq!(decide_own_vite(Said::NoTest, || step), Verdict::RunsNoTest);
    }
    assert_eq!(decide_own_vite(Said::NoTest, || Step::Said(unknown())), not_tried());
}

#[test]
fn the_nearer_config_is_read_up_to_the_root_and_a_vitest_one_comes_first() {
    let root = std::env::temp_dir().join(format!("sc-try-config-{}", std::process::id()));
    fs::create_dir_all(root.join("packages/api")).unwrap();
    fs::write(root.join("vitest.config.ts"), "").unwrap();
    assert_eq!(nearer_config(&root, "packages/api"), Nearer::None);
    std::os::unix::fs::symlink("nowhere", root.join("packages/api/vite.config.mts")).unwrap();
    assert_eq!(nearer_config(&root, "packages/api"), Nearer::Vite);
    for name in ["vitest.config.ts", "vitest.workspace.json", "vitest.projects.mjs"] {
        fs::create_dir(root.join("packages").join(name)).unwrap();
        assert_eq!(nearer_config(&root, "packages/api"), Nearer::Vitest, "{name}");
        fs::remove_dir(root.join("packages").join(name)).unwrap();
    }
    fs::remove_file(root.join("packages/api/vite.config.mts")).unwrap();
    fs::write(root.join("packages/vite.config.js"), "").unwrap();
    assert_eq!(nearer_config(&root, "packages/api"), Nearer::Vite);
    fs::remove_dir_all(&root).unwrap();
}

#[test]
fn a_command_ends_with_the_process_started_and_the_limit_stops_the_rest() {
    let mut runner = Runner { limit: Duration::from_secs(20), passed: false };
    let mut sh = |script: &str| runner.run(Command::new("sh").args(["-c", script]), true);
    let started = Instant::now();
    assert_eq!(sh("printf $CI; sleep 30 & exit 3"), (End::Exited(3), Some(b"1".to_vec())));
    assert_eq!(sh("kill -TERM $$").0, End::Signal(15));
    assert!(started.elapsed() < Duration::from_secs(15));
    assert_eq!(runner.run(&mut Command::new("/nonexistent/no-such-program"), false).0, End::NotStarted);
    runner.limit = Duration::from_millis(200);
    assert_eq!(runner.run(Command::new("sh").args(["-c", "sleep 30"]), false).0, End::Passed);
    runner.limit = Duration::from_secs(20);
    assert_eq!(runner.run(&mut Command::new("true"), false).0, End::Passed);
    assert_eq!(runner.attempt(Path::new("/"), "true", &[]), Said::Unknown(PASSED.to_string()));
}
