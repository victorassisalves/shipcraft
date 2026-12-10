//! Item 164: escaped defects. `escape add` writes a record under
//! `.shipcraft/escapes/<n>.toml`, `escape close` appends the mechanism that now
//! stops it, and `report --escapes` counts them. Measurement only: nothing
//! else reads the records.

use crate::git::{git_in, text, Repo};
use crate::refusal::{refuse, Result, Stop};
use crate::relatorio::discover;
use crate::relatorio_gh::Asker;
use serde_json::{json, Value};
use std::fs;
use std::io::{ErrorKind, Write};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

const SHIPCRAFT: &str = ".shipcraft";
const DIR: &str = ".shipcraft/escapes";
const KINDS: [&str; 4] = ["suite-case", "lint-ban", "contract-rule", "item-logic"];
/// Each mechanism: its kind and its flags, each with the field it writes, in order.
const MECHANISMS: [(&str, &[(&str, &str)]); 4] = [
    ("suite-case", &[("--suite", "path"), ("--test", "test")]),
    ("lint-ban", &[("--lint", "rule")]),
    ("contract-rule", &[("--contract", "file"), ("--section", "section")]),
    ("item-logic", &[("--item-logic", "reason")]),
];
const CLOSE_FLAGS: [&str; 6] = ["--suite", "--test", "--lint", "--contract", "--section", "--item-logic"];
const MERGED: [&str; 8] = ["pr", "list", "--state", "merged", "--limit", "1000", "--json", "number"];

/// A parsed `escape` command.
#[derive(Debug, PartialEq)]
pub enum Command<'a> {
    Add {
        from: &'a str,
        repro: &'a str,
        class: &'a str,
        found_on: Option<&'a str>,
    },
    /// The kind and its `(field, value)` lines; None when no flag was given.
    Close {
        n: u64,
        mechanism: Option<(&'static str, Vec<(&'static str, &'a str)>)>,
    },
}

/// Points 1 and 2's grammar; None is the usage refusal.
pub fn parse<'a>(args: &[&'a str]) -> Option<Command<'a>> {
    match args {
        ["add", rest @ ..] => {
            let flags = flags(rest, &["--from", "--repro", "--class", "--found-on"])?;
            let get = |name: &str| flags.iter().find(|(f, _)| *f == name).map(|(_, v)| *v);
            Some(Command::Add {
                from: get("--from")?,
                repro: get("--repro")?,
                class: get("--class")?,
                found_on: get("--found-on"),
            })
        }
        ["close", n, rest @ ..] => {
            let n = number(n.as_bytes())?;
            let flags = flags(rest, &CLOSE_FLAGS)?;
            if flags.is_empty() {
                return Some(Command::Close { n, mechanism: None });
            }
            let (kind, wanted) = MECHANISMS.iter().find(|(_, wanted)| {
                wanted.len() == flags.len() && wanted.iter().all(|(f, _)| flags.iter().any(|(g, _)| f == g))
            })?;
            let lines = wanted
                .iter()
                .map(|(f, field)| (*field, flags.iter().find(|(g, _)| g == f).map(|(_, v)| *v).expect("matched")))
                .collect();
            Some(Command::Close { n, mechanism: Some((kind, lines)) })
        }
        _ => None,
    }
}

/// Known flags, each at most once, each with a valid value.
fn flags<'a>(rest: &[&'a str], known: &[&'static str]) -> Option<Vec<(&'static str, &'a str)>> {
    let mut out: Vec<(&'static str, &'a str)> = Vec::new();
    let mut rest = rest.iter();
    while let Some(arg) = rest.next() {
        let flag = *known.iter().find(|k| *k == arg)?;
        if out.iter().any(|(f, _)| *f == flag) {
            return None;
        }
        out.push((flag, *rest.next().filter(|v| value(v))?));
    }
    Some(out)
}

/// A flag's value: non-empty, at most 300 bytes, no ASCII control character, not `--…`.
fn value(v: &str) -> bool {
    !v.is_empty() && v.len() <= 300 && !v.starts_with("--") && !v.chars().any(|c| c.is_ascii_control())
}

/// A canonical record number: 1 to 19 ASCII digits, the first not `0`.
fn number(bytes: &[u8]) -> Option<u64> {
    let ok = (1..=19).contains(&bytes.len()) && bytes[0] != b'0' && bytes.iter().all(u8::is_ascii_digit);
    ok.then(|| std::str::from_utf8(bytes).ok()?.parse().ok()).flatten()
}

/// A record's number from its file name's raw bytes, `<n>.toml`.
fn record_name(name: &[u8]) -> Option<u64> {
    number(name.strip_suffix(b".toml")?)
}

pub fn run(command: Command) -> Result<()> {
    match command {
        Command::Add { from, repro, class, found_on } => add(from, repro, class, found_on),
        Command::Close { n, mechanism } => close(n, mechanism),
    }
}

fn not_recorded(reason: String) -> Stop {
    let why = "an escaped defect is measured from a committed record of where it was found";
    let what = format!("escaped defect not recorded: {reason}");
    refuse::<()>("escape-not-recorded", what, why, "fix the cause and run shipcraft escape add again").unwrap_err()
}

fn add(from: &str, repro: &str, class: &str, found_on: Option<&str>) -> Result<()> {
    let repo = Repo::open()?;
    let root = repo.root();
    let rev = found_on.unwrap_or("HEAD");
    let oid = commit(root, rev)?.ok_or_else(|| not_recorded(format!("{rev} is not a commit")))?;
    let exists = folders(root).map_err(not_recorded)?;
    let records = list(root, exists[1]).map_err(|e| not_recorded(format!("{DIR}: {e}")))?;
    let n = records.iter().map(|(n, _)| *n).max().unwrap_or(0) + 1;
    if n > 9_999_999_999_999_999_999 {
        return Err(not_recorded("no record number left".to_string()));
    }
    let record = format!(
        "# Escaped defect {n}. Close it with `shipcraft escape close {n}` and the mechanism that stops it from coming back.\nfrom = {}\nrepro = {}\nclass = {}\nfound_on = \"{oid}\"\ndate = \"{}\"\n",
        toml_string(from),
        toml_string(repro),
        toml_string(class),
        today()
    );
    create(root, exists, &format!("{n}.toml"), record.as_bytes()).map_err(not_recorded)?;
    println!("shipcraft: escaped defect {n} recorded in {DIR}/{n}.toml; commit it");
    Ok(())
}

/// The missing folders, then the file with `create_new`; on a failure, what
/// this run created is removed, the file first, then the folders deepest first.
fn create(root: &Path, exists: [bool; 2], name: &str, bytes: &[u8]) -> std::result::Result<(), String> {
    let mut made = Vec::new();
    let mut file = None;
    let result = (|| {
        for (rel, there) in [SHIPCRAFT, DIR].into_iter().zip(exists) {
            if !there {
                fs::create_dir(root.join(rel)).map_err(|e| format!("{rel}: {e}"))?;
                made.push(root.join(rel));
            }
        }
        let rel = format!("{DIR}/{name}");
        let path = root.join(&rel);
        let mut out =
            fs::OpenOptions::new().write(true).create_new(true).open(&path).map_err(|e| format!("{rel}: {e}"))?;
        file = Some(path);
        out.write_all(bytes).and_then(|()| out.flush()).map_err(|e| format!("{rel}: {e}"))
    })();
    if result.is_err() {
        if let Some(path) = &file {
            let _ = fs::remove_file(path);
        }
        for dir in made.iter().rev() {
            let _ = fs::remove_dir(dir);
        }
    }
    result
}

fn not_closed(n: u64) -> impl Fn(String) -> Stop {
    move |reason| {
        let (why, next) =
            ("an escaped defect closes once, on its own record", "check the number with shipcraft report --escapes");
        refuse::<()>("escape-not-closed", format!("escaped defect {n} not closed: {reason}"), why, next).unwrap_err()
    }
}

fn close(n: u64, mechanism: Option<(&str, Vec<(&str, &str)>)>) -> Result<()> {
    let Some((kind, lines)) = mechanism else {
        return refuse(
            "escape-no-mechanism",
            format!("escaped defect {n} not closed: no mechanism named"),
            "an escaped defect closes only when something executable stops it from coming back",
            "name one: --suite <path> --test <name>, --lint <rule>, --contract <file> --section <section>, or --item-logic <reason>",
        );
    };
    let repo = Repo::open()?;
    let root = repo.root();
    let (rel, stop) = (format!("{DIR}/{n}.toml"), not_closed(n));
    let path = root.join(&rel);
    let meta = match folders(root).map_err(&stop)?[1].then(|| path.symlink_metadata()) {
        None => return Err(stop(format!("{rel} not found"))),
        Some(Err(e)) if e.kind() == ErrorKind::NotFound => return Err(stop(format!("{rel} not found"))),
        Some(Err(e)) => return Err(stop(format!("{rel}: {e}"))),
        Some(Ok(meta)) if !meta.file_type().is_file() => return Err(stop(format!("{rel} is not a regular file"))),
        Some(Ok(meta)) => meta,
    };
    let mut bytes = fs::read(&path).map_err(|e| stop(format!("{rel}: {e}")))?;
    match readable(&bytes) {
        None => return Err(stop(format!("{rel} is not a readable record"))),
        Some((_, Some(_))) => return Err(stop("it is closed already".to_string())),
        Some((_, None)) => {}
    }
    let sha = commit(root, "HEAD")?.ok_or_else(|| stop("HEAD is not a commit".to_string()))?;
    if !bytes.ends_with(b"\n") {
        bytes.push(b'\n');
    }
    let mut block = format!("\n[closed]\nkind = \"{kind}\"\n");
    for (field, value) in lines {
        block += &format!("{field} = {}\n", toml_string(value));
    }
    block += &format!("date = \"{}\"\nsha = \"{sha}\"\n", today());
    bytes.extend_from_slice(block.as_bytes());
    let temp = root.join(DIR).join(format!(".{n}.toml.close-{}", std::process::id()));
    replace(&temp, &path, &bytes, meta.permissions().mode() & 0o7777).map_err(|e| stop(format!("{rel}: {e}")))?;
    println!("shipcraft: escaped defect {n} closed by {kind}; commit {rel}");
    Ok(())
}

/// Writes `bytes` to `temp`, sets its mode, renames it over `path`; on a
/// failure the temporary file is removed and `path` is left as it was.
fn replace(temp: &Path, path: &Path, bytes: &[u8], mode: u32) -> std::io::Result<()> {
    let mut out = fs::OpenOptions::new().write(true).create_new(true).open(temp)?;
    let result = out
        .write_all(bytes)
        .and_then(|()| out.flush())
        .and_then(|()| fs::set_permissions(temp, fs::Permissions::from_mode(mode)))
        .and_then(|()| fs::rename(temp, path));
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}

/// `git rev-parse --verify --quiet <rev>^{commit}` in the root: its object id,
/// or None when it runs and exits non-zero.
fn commit(root: &Path, rev: &str) -> Result<Option<String>> {
    let out = git_in(root, &["rev-parse", "--verify", "--quiet", &format!("{rev}^{{commit}}")])?;
    Ok(out.status.success().then(|| text(&out.stdout).trim().to_string()))
}

/// Whether `.shipcraft` and `.shipcraft/escapes` exist as real folders, by
/// `symlink_metadata`; anything else there is the reason.
fn folders(root: &Path) -> std::result::Result<[bool; 2], String> {
    let mut exists = [false; 2];
    for (i, rel) in [SHIPCRAFT, DIR].into_iter().enumerate() {
        exists[i] = match root.join(rel).symlink_metadata() {
            Ok(meta) if meta.file_type().is_dir() => true,
            Ok(_) => return Err(format!("{rel} is not a folder")),
            Err(e) if e.kind() == ErrorKind::NotFound => false,
            Err(e) => return Err(format!("{rel}: {e}")),
        };
        if !exists[i] {
            break;
        }
    }
    Ok(exists)
}

/// The entries with a record name, in number order (none when the folder is missing).
fn list(root: &Path, exists: bool) -> std::io::Result<Vec<(u64, String)>> {
    let mut out = Vec::new();
    if !exists {
        return Ok(out);
    }
    let entries = match fs::read_dir(root.join(DIR)) {
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(out),
        entries => entries?,
    };
    for entry in entries {
        let name = entry?.file_name();
        if let Some(n) = record_name(name.as_bytes()) {
            out.push((n, format!("{n}.toml")));
        }
    }
    out.sort_unstable();
    Ok(out)
}

/// Point 3's reading: the class and the closing kind, None when not readable.
fn readable(bytes: &[u8]) -> Option<(String, Option<&'static str>)> {
    let table: toml::Table = toml::from_str(std::str::from_utf8(bytes).ok()?).ok()?;
    let string = |key: &str| table.get(key)?.as_str();
    for key in ["from", "repro", "class"] {
        if string(key)?.chars().any(|c| c.is_ascii_control()) {
            return None;
        }
    }
    string("found_on")?;
    string("date")?;
    let closed = match table.get("closed") {
        None => None,
        Some(closed) => {
            let kind = closed.as_table()?.get("kind")?.as_str()?;
            Some(*KINDS.iter().find(|k| **k == kind)?)
        }
    };
    Some((string("class")?.to_string(), closed))
}

fn toml_string(value: &str) -> String {
    toml::Value::String(value.to_string()).to_string()
}

/// Today's date in UTC, `YYYY-MM-DD`.
fn today() -> String {
    let secs = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs());
    civil((secs / 86_400) as i64)
}

/// The proleptic Gregorian date of a day count since 1970-01-01.
fn civil(days: i64) -> String {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!("{year:04}-{month:02}-{day:02}")
}

/// Point 3: `report --escapes [--json]`, always exit 0.
pub fn report(as_json: bool) -> Result<()> {
    let out = match discover() {
        None => not_read("no git repository found", as_json),
        Some((root, _)) => match folders(&root).and_then(|e| list(&root, e[1]).map_err(|e| format!("{DIR}: {e}"))) {
            Err(reason) => not_read(&reason, as_json),
            Ok(records) => {
                let tally = tally(&root, &records);
                let merged = Asker::new(&root, None).ask(&MERGED, crate::findings::merged).map(|mut prs| {
                    prs.sort_unstable();
                    prs.dedup();
                    prs.len() as u64
                });
                summary(&tally, merged, as_json)
            }
        },
    };
    print!("{out}");
    Ok(())
}

fn not_read(reason: &str, as_json: bool) -> String {
    match as_json {
        true => format!("{}\n", json!({"kind": "escapes_not_read", "reason": reason})),
        false => format!("escaped defects not read: {reason}\n"),
    }
}

#[derive(Default)]
struct Tally {
    open: u64,
    closed_by: [u64; 4],
    /// Each class with its total and open count, in the report's order.
    classes: Vec<(String, u64, u64)>,
    not_read: Vec<String>,
}

fn tally(root: &Path, records: &[(u64, String)]) -> Tally {
    let mut tally = Tally::default();
    for (_, name) in records {
        let path = root.join(DIR).join(name);
        let bytes = match path.symlink_metadata() {
            Ok(meta) if !meta.file_type().is_file() => continue,
            Ok(_) => fs::read(&path).ok(),
            Err(_) => None,
        };
        let Some((class, closed)) = bytes.as_deref().and_then(readable) else {
            tally.not_read.push(name.clone());
            continue;
        };
        match closed {
            Some(kind) => tally.closed_by[KINDS.iter().position(|k| *k == kind).expect("a kind")] += 1,
            None => tally.open += 1,
        }
        let at = match tally.classes.iter().position(|(c, _, _)| *c == class) {
            Some(at) => at,
            None => {
                tally.classes.push((class, 0, 0));
                tally.classes.len() - 1
            }
        };
        tally.classes[at].1 += 1;
        tally.classes[at].2 += u64::from(closed.is_none());
    }
    tally.classes.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.as_bytes().cmp(b.0.as_bytes())));
    tally
}

/// Escaped defects per 10 merged PRs, in tenths rounded half up.
fn rate(t: u64, m: u64) -> String {
    let r = (u128::from(t) * 200 + u128::from(m)) / (2 * u128::from(m));
    format!("{}.{}", r / 10, r % 10)
}

fn summary(tally: &Tally, merged: std::result::Result<u64, String>, as_json: bool) -> String {
    let closed: u64 = tally.closed_by.iter().sum();
    let total = tally.open + closed;
    if as_json {
        let (prs, per_10, reason) = match &merged {
            Ok(0) => (json!(0), Value::Null, Value::Null),
            Ok(m) => (json!(m), json!(rate(total, *m)), Value::Null),
            Err(reason) => (Value::Null, Value::Null, json!(reason)),
        };
        let closed_by: serde_json::Map<String, Value> =
            KINDS.iter().zip(tally.closed_by).map(|(k, c)| (k.to_string(), json!(c))).collect();
        let classes: Vec<Value> =
            tally.classes.iter().map(|(c, t, o)| json!({"class": c, "total": t, "open": o})).collect();
        let line = json!({"kind": "escapes", "total": total, "open": tally.open, "closed": closed,
            "merged_prs": prs, "per_10_prs": per_10, "merged_prs_not_read": reason,
            "closed_by": closed_by, "classes": classes, "not_read": tally.not_read});
        return format!("{line}\n");
    }
    let mut out = format!("escaped defects: {total} ({} open, {closed} closed)\n", tally.open);
    out += &match merged {
        Ok(0) => "per 10 merged PRs: no merged PR\n".to_string(),
        Ok(m) => format!("per 10 merged PRs: {} ({total} in {m} merged PRs)\n", rate(total, m)),
        Err(reason) => format!("per 10 merged PRs: not read ({reason})\n"),
    };
    let by: Vec<String> = KINDS.iter().zip(tally.closed_by).map(|(k, c)| format!("{k} {c}")).collect();
    out += &format!("closed by: {}\n", by.join(", "));
    for (class, count, open) in &tally.classes {
        out += &format!("class {class}: {count} ({open} open)\n");
    }
    if !tally.not_read.is_empty() {
        out += &format!("not read: {}\n", tally.not_read.join(", "));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_grammar() {
        fn add<'a>(args: &[&'a str]) -> Option<Command<'a>> {
            parse(&[&["add"], args].concat())
        }
        assert_eq!(
            add(&["--class", "c", "--from", "PR 1", "--repro", "t.sh", "--found-on", "abc"]),
            Some(Command::Add { from: "PR 1", repro: "t.sh", class: "c", found_on: Some("abc") })
        );
        let long = "x".repeat(301);
        for bad in [
            &["--from", "a", "--repro", "b"][..],
            &["--from", "a", "--from", "a", "--repro", "b", "--class", "c"],
            &["--from", "", "--repro", "b", "--class", "c"],
            &["--from", "a\nb", "--repro", "b", "--class", "c"],
            &["--from", "a\u{7f}", "--repro", "b", "--class", "c"],
            &["--from", "--x", "--repro", "b", "--class", "c"],
            &["--from", &long, "--repro", "b", "--class", "c"],
            &["--from", "a", "--repro", "b", "--class"],
            &["--from", "a", "--repro", "b", "--class", "c", "--lint", "x"],
        ] {
            assert_eq!(add(bad), None, "{bad:?}");
        }
        assert!(add(&["--from", &"é".repeat(150), "--repro", "b", "--class", "c"]).is_some());
        assert_eq!(parse(&["add"]), None);
    }

    #[test]
    fn close_grammar() {
        let mech = |args: &[&'static str]| match parse(args) {
            Some(Command::Close { mechanism, .. }) => Some(mechanism),
            _ => None,
        };
        assert_eq!(parse(&["close", "3"]), Some(Command::Close { n: 3, mechanism: None }));
        assert_eq!(
            mech(&["close", "3", "--test", "t", "--suite", "s"]),
            Some(Some(("suite-case", vec![("path", "s"), ("test", "t")])))
        );
        assert_eq!(
            mech(&["close", "9", "--section", "7", "--contract", "f"]),
            Some(Some(("contract-rule", vec![("file", "f"), ("section", "7")])))
        );
        assert_eq!(mech(&["close", "1", "--lint", "x"]), Some(Some(("lint-ban", vec![("rule", "x")]))));
        assert_eq!(mech(&["close", "1", "--item-logic", "y"]), Some(Some(("item-logic", vec![("reason", "y")]))));
        for bad in [
            &["close"][..],
            &["close", "007"],
            &["close", "12345678901234567890"],
            &["close", "1", "--suite", "s"],
            &["close", "1", "--section", "s"],
            &["close", "1", "--lint", "a", "--item-logic", "b"],
            &["close", "1", "--lint", "a", "--lint", "a"],
            &["close", "1", "--lint"],
            &["close", "1", "x"],
        ] {
            assert_eq!(parse(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn record_names() {
        assert_eq!(record_name(b"12.toml"), Some(12));
        assert_eq!(record_name(b"9999999999999999999.toml"), Some(9_999_999_999_999_999_999));
        for name in [&b"007.toml"[..], b"0.toml", b"notes.md", b"12345678901234567890.toml", b"\xff.toml", b"1.TOML"] {
            assert_eq!(record_name(name), None, "{name:?}");
        }
    }

    #[test]
    fn reading() {
        let base = "from = \"a\"\nrepro = \"b\"\nclass = \"c\"\nfound_on = \"x\"\ndate = \"d\"\n";
        assert_eq!(readable(base.as_bytes()), Some(("c".to_string(), None)));
        let closed = format!("{base}\n[closed]\nkind = \"lint-ban\"\n");
        assert_eq!(readable(closed.as_bytes()), Some(("c".to_string(), Some("lint-ban"))));
        for bad in [
            format!("{base}\n[closed]\nkind = \"other\"\n"),
            format!("{base}closed = 1\n"),
            format!("{base}\n[closed]\n"),
            format!("{base}from = \"again\"\n"),
            base.replace("date = \"d\"\n", ""),
            base.replace("\"a\"", "1"),
            base.replace("\"a\"", "\"a\\u0007\""),
        ] {
            assert_eq!(readable(bad.as_bytes()), None, "{bad}");
        }
        assert_eq!(readable(b"\xff"), None);
        // The bytes go to the crate as they are: it reads a leading BOM itself.
        assert!(readable(format!("\u{feff}{base}").as_bytes()).is_some());
    }

    #[test]
    fn strings_read_back() {
        for v in ["plain", "it's \"quoted\"", "back\\slash", "ação ✓", "'''"] {
            let line = format!("v = {}\n", toml_string(v));
            let table: toml::Table = toml::from_str(&line).unwrap();
            assert_eq!(table["v"].as_str(), Some(v), "{line}");
        }
    }

    #[test]
    fn dates() {
        assert_eq!(civil(0), "1970-01-01");
        assert_eq!(civil(59), "1970-03-01");
        assert_eq!(civil(11_016), "2000-02-29");
        assert_eq!(civil(20_796), "2026-12-09");
        assert_eq!(today().len(), 10);
    }

    #[test]
    fn rates() {
        assert_eq!(rate(1, 3), "3.3");
        assert_eq!(rate(1, 4), "2.5");
        assert_eq!(rate(1, 80), "0.1");
        assert_eq!(rate(1, 400), "0.0");
        assert_eq!(rate(3, 20), "1.5");
        assert_eq!(rate(0, 7), "0.0");
        assert_eq!(rate(2, 3), "6.7");
    }

    #[test]
    fn text_summary() {
        let tally = Tally {
            open: 2,
            closed_by: [1, 0, 0, 1],
            classes: vec![("b".into(), 2, 1), ("a".into(), 1, 1), ("c".into(), 1, 0)],
            not_read: vec!["5.toml".into()],
        };
        assert_eq!(
            summary(&tally, Ok(20), false),
            "escaped defects: 4 (2 open, 2 closed)\nper 10 merged PRs: 2.0 (4 in 20 merged PRs)\n\
             closed by: suite-case 1, lint-ban 0, contract-rule 0, item-logic 1\n\
             class b: 2 (1 open)\nclass a: 1 (1 open)\nclass c: 1 (0 open)\nnot read: 5.toml\n"
        );
        assert!(summary(&tally, Ok(0), false).contains("per 10 merged PRs: no merged PR\n"));
        assert!(summary(&tally, Err("gh failed".into()), false).contains("per 10 merged PRs: not read (gh failed)\n"));
        let json: Value = serde_json::from_str(&summary(&tally, Err("gh failed".into()), true)).unwrap();
        assert_eq!(json["merged_prs"], Value::Null);
        assert_eq!(json["merged_prs_not_read"], "gh failed");
        assert_eq!(json["closed_by"]["item-logic"], 1);
        assert_eq!(json["classes"][0], json!({"class": "b", "total": 2, "open": 1}));
        let json: Value = serde_json::from_str(&summary(&tally, Ok(0), true)).unwrap();
        assert_eq!((json["merged_prs"].clone(), json["per_10_prs"].clone()), (json!(0), Value::Null));
    }
}
