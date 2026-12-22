//! Item 166: the Cargo map. A cargo-nextest case id
//! `<package>::<binary>::<test path>` is held by the one locked file of that
//! integration-test binary that declares `fn <last part of the test path>`.

use std::fs;
use std::path::Path;

/// One integration-test binary: its package's folder (from the suite's root,
/// empty at the root), its package name, its name and its files, each with
/// its text (comments left out), None when it cannot be read as UTF-8.
struct Binary {
    dir: String,
    package: String,
    name: String,
    files: Vec<(String, Option<Vec<u8>>)>,
}

/// The binaries of a suite's locked files, and the `src/` files of their
/// packages, read once from the tree when the map is built.
pub struct Cargo {
    binaries: Vec<Binary>,
    /// Each package folder's present `.rs` files under `<dir>/src/`.
    src: Vec<(String, Vec<Option<Vec<u8>>>)>,
}

impl Cargo {
    /// The Cargo map of `cases` over the suite's `locked` files and its
    /// `present` files (both from the suite's root), reading the tree at
    /// `root`; None unless it gives every case, of at least one, a file.
    pub fn of(root: &Path, locked: &[String], present: &[String], cases: &[&str]) -> Option<Cargo> {
        if cases.is_empty() {
            return None;
        }
        let map = Cargo::new(root, locked, present);
        cases.iter().all(|case| map.holder(case).is_some()).then_some(map)
    }

    fn new(root: &Path, locked: &[String], present: &[String]) -> Cargo {
        let mut binaries: Vec<Binary> = Vec::new();
        for (dir, name) in locked.iter().flat_map(|rel| binary_roots(rel)) {
            let Some(package) = package(&root.join(&dir).join("Cargo.toml")) else { continue };
            if binaries.iter().any(|b| b.dir == dir && b.name == name) {
                continue;
            }
            let roots = [format!("{}tests/{name}.rs", slash(&dir)), format!("{}tests/{name}/main.rs", slash(&dir))];
            let folder = format!("{}tests/{name}/", slash(&dir));
            let files = locked
                .iter()
                .filter(|rel| roots.contains(rel) || (rel.starts_with(&folder) && rel.ends_with(".rs")))
                .map(|rel| (rel.clone(), text(&root.join(rel))))
                .collect();
            binaries.push(Binary { dir, package, name, files });
        }
        let mut src: Vec<(String, Vec<Option<Vec<u8>>>)> = Vec::new();
        for binary in &binaries {
            if src.iter().any(|(dir, _)| *dir == binary.dir) {
                continue;
            }
            let under = format!("{}src/", slash(&binary.dir));
            let mut rels: Vec<&String> =
                present.iter().chain(locked).filter(|rel| rel.starts_with(&under) && rel.ends_with(".rs")).collect();
            rels.sort();
            rels.dedup();
            src.push((binary.dir.clone(), rels.iter().map(|rel| text(&root.join(rel))).collect()));
        }
        Cargo { binaries, src }
    }

    /// The one file that holds `case`; None in any doubt.
    pub fn holder(&self, case: &str) -> Option<String> {
        let parts: Vec<&str> = case.split("::").collect();
        let [package, name, .., last] = parts[..] else { return None };
        if name.contains('/') || last.is_empty() {
            return None;
        }
        let binaries: Vec<&Binary> = self.binaries.iter().filter(|b| b.package == package && b.name == name).collect();
        let [binary] = binaries[..] else { return None };
        let (_, src) = self.src.iter().find(|(dir, _)| *dir == binary.dir)?;
        if src.iter().any(|text| text.as_ref().is_none_or(|text| declares(text, last.as_bytes()))) {
            return None;
        }
        let mut holder = None;
        for (rel, text) in &binary.files {
            if declares(text.as_ref()?, last.as_bytes()) {
                if holder.is_some() {
                    return None;
                }
                holder = Some(rel.clone());
            }
        }
        holder
    }
}

/// `dir/` for a package folder, empty at the suite's root.
fn slash(dir: &str) -> String {
    if dir.is_empty() {
        String::new()
    } else {
        format!("{dir}/")
    }
}

/// The package folder and binary name of each binary `rel` is the root file
/// of: `<dir>/tests/<bin>.rs` or `<dir>/tests/<bin>/main.rs` (a path can fit
/// both).
fn binary_roots(rel: &str) -> Vec<(String, String)> {
    let parts: Vec<&str> = rel.split('/').collect();
    let n = parts.len();
    let mut roots = Vec::new();
    if n >= 2 && parts[n - 2] == "tests" {
        if let Some(name) = parts[n - 1].strip_suffix(".rs").filter(|name| !name.is_empty()) {
            roots.push((parts[..n - 2].join("/"), name.to_string()));
        }
    }
    if n >= 3 && parts[n - 3] == "tests" && parts[n - 1] == "main.rs" && !parts[n - 2].is_empty() {
        roots.push((parts[..n - 3].join("/"), parts[n - 2].to_string()));
    }
    roots
}

/// The `[package] name` of a manifest that leaves its test targets to
/// Cargo's file rule (no `[[test]]`, no `autotests = false`); None otherwise.
fn package(manifest: &Path) -> Option<String> {
    let bytes = fs::read(manifest).ok()?;
    let table: toml::Table = toml::from_str(std::str::from_utf8(&bytes).ok()?).ok()?;
    if table.contains_key("test") {
        return None;
    }
    let package = table.get("package")?.as_table()?;
    if package.get("autotests").and_then(toml::Value::as_bool) == Some(false) {
        return None;
    }
    package.get("name")?.as_str().map(str::to_string)
}

/// A file's text as UTF-8 with each `//` to the end of its line left out;
/// None when it cannot be read or is not UTF-8.
fn text(path: &Path) -> Option<Vec<u8>> {
    let bytes = fs::read(path).ok()?;
    let text = String::from_utf8(bytes).ok()?;
    let lines: Vec<&str> = text.split('\n').map(|line| line.split_once("//").map_or(line, |(code, _)| code)).collect();
    Some(lines.join("\n").into_bytes())
}

fn ident(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || byte == b'_'
}

/// Whether `text` declares `fn <name>`: `fn` after the start or a byte that
/// is not an ASCII letter, digit or `_`, one or more ASCII whitespace bytes
/// (space, tab, LF, VT, FF, CR),
/// `name`, then the end or such a byte.
fn declares(text: &[u8], name: &[u8]) -> bool {
    (0..text.len()).any(|at| {
        if !text[at..].starts_with(b"fn") || (at > 0 && ident(text[at - 1])) {
            return false;
        }
        let rest = &text[at + 2..];
        let spaces = rest.iter().take_while(|b| b" \t\n\x0b\x0c\r".contains(b)).count();
        spaces > 0 && rest[spaces..].starts_with(name) && rest.get(spaces + name.len()).is_none_or(|&b| !ident(b))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    struct Tree(PathBuf);

    impl Tree {
        fn new(files: &[(&str, &[u8])]) -> Tree {
            let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos();
            let root = std::env::temp_dir().join(format!("shipcraft-cargo-map-{}-{nanos}", std::process::id()));
            for (rel, bytes) in files {
                let path = root.join(rel);
                fs::create_dir_all(path.parent().unwrap()).unwrap();
                fs::write(path, bytes).unwrap();
            }
            Tree(root)
        }

        fn holder(&self, locked: &[&str], present: &[&str], case: &str) -> Option<String> {
            let locked: Vec<String> = locked.iter().map(|s| s.to_string()).collect();
            let present: Vec<String> = present.iter().map(|s| s.to_string()).collect();
            Cargo::of(&self.0, &locked, &present, &[case]).and_then(|map| map.holder(case))
        }
    }

    impl Drop for Tree {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    const PKG: &[u8] = b"[package]\nname = \"demo-pkg\"\n";

    #[test]
    fn declarations_need_fn_whitespace_and_whole_names() {
        assert!(declares(b"fn unit_ok() {}", b"unit_ok"));
        assert!(declares(b"#[test]\nfn\tunit_ok(", b"unit_ok"));
        assert!(declares(b"async fn\n unit_ok", b"unit_ok"));
        assert!(declares(b"(fn unit_ok", b"unit_ok"));
        assert!(!declares(b"fn unit_ok_more()", b"unit_ok"));
        assert!(!declares(b"fnunit_ok()", b"unit_ok"));
        assert!(!declares(b"my_fn unit_ok()", b"unit_ok"));
        assert!(!declares(b"fn tests() {}", b"unit_ok"));
        assert!(declares(b"fn x", b"x"));
        assert!(!declares(b"fn ", b"x"));
        assert!(declares(b"fn\x0b\x0cname(", b"name"));
    }

    #[test]
    fn comments_to_the_end_of_the_line_are_left_out() {
        let tree = Tree::new(&[("a.rs", b"// fn unit_ok\nfn b() {} // fn unit_ok\nfn c")]);
        let text = text(&tree.0.join("a.rs")).unwrap();
        assert!(!declares(&text, b"unit_ok"));
        assert!(declares(&text, b"c"));
        assert_eq!(super::text(&tree.0.join("missing.rs")), None);
    }

    #[test]
    fn binary_roots_are_tests_files_and_tests_folders_main() {
        let roots = |rel| binary_roots(rel);
        assert_eq!(roots("tests/api.rs"), vec![(String::new(), "api".into())]);
        assert_eq!(roots("crates/x/tests/suite/main.rs"), vec![("crates/x".into(), "suite".into())]);
        assert_eq!(
            roots("x/tests/tests/main.rs"),
            vec![("x/tests".into(), "main".into()), ("x".into(), "tests".into())]
        );
        for rel in ["crates/x/tests/suite/helper.rs", "src/lib.rs", "tests/.rs", "main.rs"] {
            assert!(roots(rel).is_empty(), "{rel}");
        }
    }

    #[test]
    fn manifests_without_a_name_or_with_their_own_tests_give_no_package() {
        let tree = Tree::new(&[
            ("a/Cargo.toml", PKG),
            ("b/Cargo.toml", b"[workspace]\nmembers = []\n"),
            ("c/Cargo.toml", b"[package]\nname = \"c\"\n[[test]]\nname = \"t\"\npath = \"t.rs\"\n"),
            ("d/Cargo.toml", b"[package]\nname = \"d\"\nautotests = false\n"),
            ("e/Cargo.toml", b"[package\n"),
            ("f/Cargo.toml", b"[package]\nname = \"\xff\"\n"),
            ("g/Cargo.toml", b"[package]\nname = 1\n"),
        ]);
        assert_eq!(package(&tree.0.join("a/Cargo.toml")), Some("demo-pkg".into()));
        for dir in ["b", "c", "d", "e", "f", "g", "missing"] {
            assert_eq!(package(&tree.0.join(dir).join("Cargo.toml")), None, "{dir}");
        }
    }

    #[test]
    fn a_case_is_held_by_the_one_declaring_file_of_its_binary() {
        let tree = Tree::new(&[
            ("Cargo.toml", PKG),
            ("tests/api.rs", b"#[test]\nfn top_ok() {}\nmod inner { #[test] fn nested_fails() {} }\n"),
            ("tests/suite/main.rs", b"mod helper;\n#[test]\nfn in_main() {}\n"),
            ("tests/suite/helper.rs", b"#[test]\nfn in_helper() {}\n"),
            ("src/lib.rs", b"mod config { #[test] fn unit_ok() {} }\n"),
        ]);
        let locked = ["tests/api.rs", "tests/suite/main.rs", "tests/suite/helper.rs"];
        let present = ["Cargo.toml", "src/lib.rs"];
        let holder = |case| tree.holder(&locked, &present, case);
        assert_eq!(holder("demo-pkg::api::top_ok").as_deref(), Some("tests/api.rs"));
        assert_eq!(holder("demo-pkg::api::inner::nested_fails").as_deref(), Some("tests/api.rs"));
        assert_eq!(holder("demo-pkg::suite::in_main").as_deref(), Some("tests/suite/main.rs"));
        assert_eq!(holder("demo-pkg::suite::in_helper").as_deref(), Some("tests/suite/helper.rs"));
        for case in [
            "demo-pkg::config::tests::unit_ok",
            "demo-pkg::unit_ok",
            "demo-pkg::bin/api::top_ok",
            "other::api::top_ok",
            "demo-pkg::api::missing",
            "demo-pkg::api::",
            "demo-pkg::suite::top_ok",
        ] {
            assert_eq!(holder(case), None, "{case}");
        }
    }

    #[test]
    fn doubt_is_no_file() {
        let tree = Tree::new(&[
            ("a/Cargo.toml", PKG),
            ("a/tests/t/main.rs", b"mod x; mod y;\n"),
            ("a/tests/t/x.rs", b"fn same() {}\nfn only_x() {}\n"),
            ("a/tests/t/y.rs", b"fn same() {}\n"),
            ("a/tests/bad.rs", b"fn ok() {}\n"),
            ("a/tests/bad/m.rs", b"\xff"),
            ("a/tests/lib.rs", b"fn in_src() {}\n"),
            ("a/src/lib.rs", b"fn in_src() {}\n"),
            ("b/Cargo.toml", PKG),
            ("b/tests/dup.rs", b"fn from_b() {}\n"),
            ("c/Cargo.toml", PKG),
            ("c/tests/dup.rs", b"fn from_c() {}\n"),
        ]);
        let locked = [
            "a/tests/t/main.rs",
            "a/tests/t/x.rs",
            "a/tests/t/y.rs",
            "a/tests/bad.rs",
            "a/tests/bad/m.rs",
            "a/tests/lib.rs",
            "b/tests/dup.rs",
            "c/tests/dup.rs",
        ];
        let present = ["a/src/lib.rs"];
        let holder = |case| tree.holder(&locked, &present, case);
        assert_eq!(holder("demo-pkg::t::only_x").as_deref(), Some("a/tests/t/x.rs"));
        for case in ["demo-pkg::t::same", "demo-pkg::bad::ok", "demo-pkg::lib::in_src", "demo-pkg::dup::from_b"] {
            assert_eq!(holder(case), None, "{case}");
        }
        let unreadable = ["a/src/gone.rs"];
        assert_eq!(tree.holder(&locked, &unreadable, "demo-pkg::t::only_x"), None);
    }

    #[test]
    fn the_map_needs_every_case_mapped() {
        let tree = Tree::new(&[("Cargo.toml", PKG), ("tests/api.rs", b"fn a() {}\n")]);
        let locked = vec!["tests/api.rs".to_string()];
        assert!(Cargo::of(&tree.0, &locked, &[], &["demo-pkg::api::a"]).is_some());
        assert!(Cargo::of(&tree.0, &locked, &[], &["demo-pkg::api::a", "demo-pkg::lib_test"]).is_none());
        assert!(Cargo::of(&tree.0, &locked, &[], &[]).is_none());
    }
}
