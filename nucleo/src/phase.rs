//! Item 160: `shipcraft phase`, how a phase ended, in a file a program reads
//! (`<git path shipcraft/phase>/<red|green>.json`, one per worktree, never
//! versioned), with a handoff for the next phase; and `status`'s line on it.
//! `ok` is the one result checked against git. No run-log row.

use crate::git::{git_in, text, Repo, Snapshot};
use crate::lock::{valid_reason, Lock, State, LOCK_DIR};
use crate::medicao::lock_id;
use crate::refusal::{failed, refuse, Result};
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::{Read, Write};
use std::path::Path;

const HEADINGS: [&str; 3] = ["Done:", "Locked:", "Next needs:"];
const PHASES: [&str; 2] = ["red", "green"];
const RESULTS: [&str; 3] = ["ok", "wrong-test", "blocked"];

/// The command line, already in its grammar.
pub struct Args<'a> {
    phase: &'a str,
    result: &'a str,
    reason: Option<&'a str>,
    tests: Vec<&'a str>,
    interface: Option<&'a str>,
    handoff: &'a str,
}

/// The result file: exactly these keys, in this order.
#[derive(Serialize, Deserialize)]
struct Record {
    format: u64,
    phase: String,
    result: String,
    head: String,
    lock: String,
    tests: Vec<String>,
    reason: String,
    interface: String,
    handoff: String,
    at: String,
}

/// The HEAD commit's open locks, by path: a lock that does not parse counts as open.
type Open = Vec<(String, Option<Lock>)>;

/// Point 1's syntax, before anything is read: the phase, then the options in
/// any order, each once except `--test`; None is the usage error.
pub fn parse<'a>(args: &[&'a str]) -> Option<Args<'a>> {
    let (phase, rest) = args.split_first()?;
    let (mut result, mut reason, mut interface, mut handoff, mut tests) = (None, None, None, None, Vec::new());
    let mut rest = rest.iter();
    while let Some(option) = rest.next() {
        let value = *rest.next()?;
        match *option {
            "--result" if result.is_none() && RESULTS.contains(&value) => result = Some(value),
            "--reason" if reason.is_none() && valid_reason(value) => reason = Some(value),
            "--interface" if interface.is_none() && valid_reason(value) => interface = Some(value),
            "--handoff" if handoff.is_none() => handoff = Some(value),
            "--test" => tests.push(value),
            _ => return None,
        }
    }
    let (result, handoff) = (result?, handoff?);
    let wrong = result == "wrong-test";
    let fits = PHASES.contains(phase)
        && reason.is_some() == (result != "ok")
        && tests.is_empty() != wrong
        && (wrong || interface.is_none())
        && (!wrong || *phase == "green");
    fits.then_some(Args { phase, result, reason, tests, interface, handoff })
}

pub fn run(args: &Args) -> Result<()> {
    let repo = Repo::open()?;
    let head = repo.head()?.ok_or_else(|| failed("phase needs a commit at HEAD"))?;
    let handoff = match read_handoff(args.handoff) {
        Ok(text) => text,
        Err(problem) => {
            return refuse(
                "phase-handoff-invalid",
                format!("the handoff {problem}"),
                "the next phase starts from this text, so it has the three headings Done:, Locked: and Next needs:, each with a line under it, in at most 20 lines",
                "fix the handoff and run shipcraft phase again",
            )
        }
    };
    let open = open_locks(&repo, &head);
    let lock = match args.result {
        "ok" => {
            let fact = if args.phase == "red" { red_fact(&repo, open.as_deref()) } else { green_fact(&repo, open) };
            match fact {
                Ok(lock) => lock,
                Err(fact) => {
                    return refuse(
                        "phase-ok-without-fact",
                        format!("phase {} cannot end ok: {fact}", args.phase),
                        "ok is the one result checked against git: a RED ends with its lock committed and open, a GREEN with that lock closed",
                        "commit the phase's work, or end the phase with --result blocked --reason <why>",
                    )
                }
            }
        }
        "wrong-test" => {
            let open = open.unwrap_or_default();
            let holder =
                |id: &str| open.iter().find(|(_, lock)| lock.as_ref().is_some_and(|l| l.cases.iter().any(|c| c == id)));
            if let Some(id) = args.tests.iter().find(|id| holder(id).is_none()) {
                return refuse(
                    "phase-unknown-test",
                    format!("{id} is not a case of an open lock at HEAD"),
                    "a wrong test is reported by the id the lock holds, so the repair knows which locked case to fix",
                    "name the case as the open lock lists it (shipcraft status names the lock), or end the phase with --result blocked --reason <why>",
                );
            }
            holder(args.tests[0]).map(|(path, _)| lock_id(path)).unwrap_or_default()
        }
        _ => match open.as_deref() {
            Some([(path, _)]) => lock_id(path),
            _ => String::new(),
        },
    };
    let record = Record {
        format: 1,
        phase: args.phase.to_string(),
        result: args.result.replace('-', "_"),
        head,
        lock,
        tests: args.tests.iter().map(|t| t.to_string()).collect(),
        reason: args.reason.unwrap_or_default().to_string(),
        interface: args.interface.unwrap_or_default().to_string(),
        handoff,
        at: now(),
    };
    let folder = repo.path(&repo.text(&["rev-parse", "--git-path", "shipcraft/phase"])?);
    let made = fs::create_dir_all(&folder);
    // The absolute path, as the reader of the output line opens it.
    let path = fs::canonicalize(&folder).unwrap_or(folder).join(format!("{}.json", args.phase));
    let json = serde_json::to_string(&record).expect("a result always serializes") + "\n";
    if let Err(e) = made.and_then(|()| write(&path, json.as_bytes())) {
        return refuse(
            "phase-write-failed",
            format!("the phase result could not be written to {} ({e})", path.display()),
            "the result is the one fact the session that starts the phases reads, so a phase never ends on a result that was not recorded; an earlier result is left as it was",
            format!("make {} writable and run shipcraft phase again", path.display()),
        );
    }
    println!("shipcraft: phase {} ended {}, recorded in {}", args.phase, args.result, path.display());
    Ok(())
}

/// The handoff's reader: `-` is stdin, a file is read from the folder `phase`
/// runs in; a leading byte order mark is dropped and each CRLF becomes LF.
/// The text with LF line endings and a final LF, or the first problem.
fn read_handoff(source: &str) -> std::result::Result<String, String> {
    let mut bytes = Vec::new();
    let read = match source {
        "-" => std::io::stdin().read_to_end(&mut bytes).map(drop),
        file => fs::read(file).map(|read| bytes = read),
    };
    read.map_err(|e| format!("could not be read ({e})"))?;
    let text = String::from_utf8(bytes).map_err(|_| "is not UTF-8")?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(&text).replace("\r\n", "\n");
    if text.contains('\r') {
        return Err("has a carriage return".into());
    }
    if text.is_empty() {
        return Err("is empty".into());
    }
    // A final LF ends the last line without adding one.
    let lines: Vec<&str> = text.strip_suffix('\n').unwrap_or(&text).split('\n').collect();
    if lines.len() > 20 {
        return Err(format!("has {} lines, more than 20", lines.len()));
    }
    // The headings seen so far, in order, and whether each has a non-empty line under it.
    let (mut seen, mut filled) = (0, [false; 3]);
    for (n, line) in lines.iter().enumerate() {
        let n = n + 1;
        match HEADINGS.iter().position(|heading| heading == line) {
            Some(at) if at < seen => return Err(format!("line {n} repeats {line}")),
            Some(at) if at > seen => return Err(format!("line {n} has {line} out of order")),
            Some(_) => seen += 1,
            None if line.trim_matches([' ', '\t']).is_empty() => {}
            None if seen == 0 => return Err(format!("line {n} comes before Done:")),
            None => filled[seen - 1] = true,
        }
    }
    if let Some(at) = (0..seen).find(|at| !filled[*at]) {
        return Err(format!("{} has no line under it", HEADINGS[at]));
    }
    match HEADINGS.get(seen) {
        Some(heading) => Err(format!("{heading} is missing")),
        None => Ok(lines.join("\n") + "\n"),
    }
}

/// The open locks of a commit's tree; None when git cannot read them.
fn open_locks(repo: &Repo, commit: &str) -> Option<Open> {
    let snapshot = Snapshot::Commit(commit.to_string());
    let mut open = Open::new();
    for path in repo.list(&snapshot, LOCK_DIR).ok()?.into_iter().filter(|p| p.ends_with(".json")) {
        let lock = Lock::parse(&repo.read(&snapshot, &path).ok()??);
        if lock.as_ref().is_none_or(Lock::is_open) {
            open.push((path, lock));
        }
    }
    Some(open)
}

/// A RED's fact: exactly one open lock at HEAD, its files as HEAD has them in
/// the index and the working tree. The lock's id, or the first fact missing.
fn red_fact(repo: &Repo, open: Option<&[(String, Option<Lock>)]>) -> std::result::Result<String, String> {
    let (path, lock) = match open.unwrap_or_default() {
        [] => return Err("HEAD holds no open lock".into()),
        [one] => one,
        many => return Err(format!("HEAD holds {} open locks", many.len())),
    };
    for file in lock.iter().flat_map(|lock| lock.files.keys()) {
        for cached in [&[][..], &["--cached"][..]] {
            let args = [&["diff", "--quiet", "--no-ext-diff"], cached, &["HEAD", "--", file]].concat();
            // Exit 1 is a difference; a diff that fails proves nothing either.
            if !git_in(repo.root(), &args).is_ok_and(|out| out.status.success()) {
                return Err(format!("{file} differs from HEAD"));
            }
        }
    }
    Ok(lock_id(path))
}

/// A GREEN's fact: no open lock at HEAD, nothing pending under the locks
/// folder, and a commit since the base that closes a lock. That lock's id, or
/// the first fact missing (a git read that fails: the last one).
fn green_fact(repo: &Repo, open: Option<Open>) -> std::result::Result<String, String> {
    let base = crate::unjudged::base(repo);
    let none = format!("no lock was closed since {}", base.as_deref().unwrap_or("the first commit"));
    let Some(open) = open else { return Err(none) };
    if let Some((path, _)) = open.first() {
        return Err(format!("HEAD still holds an open lock, {path}"));
    }
    let mut pending = Vec::new();
    for args in [
        &["diff", "--no-renames", "--name-only", "-z", "HEAD", "--", LOCK_DIR][..],
        &["diff", "--no-renames", "--name-only", "-z", "--cached", "HEAD", "--", LOCK_DIR],
        // Every untracked path, ignored ones too: an ignore rule never hides an uncommitted lock.
        &["ls-files", "-z", "--others", "--", LOCK_DIR],
    ] {
        let Ok(out) = repo.run(args) else { return Err(none) };
        pending.extend(out.split(|b| *b == 0).filter(|p| !p.is_empty()).map(text));
    }
    pending.sort();
    match pending.first() {
        Some(path) => Err(format!("{path} is not committed")),
        None => closed_since(repo, base.as_deref()).ok_or(none),
    }
}

/// HEAD's first-parent chain since the base (the whole chain with no base),
/// nearest first, only the commits that change the locks folder when `locks`;
/// None when git cannot list it.
fn chain(repo: &Repo, base: Option<&str>, locks: bool) -> Option<Vec<String>> {
    let not = base.map(|base| format!("^{base}"));
    let mut args = vec!["rev-list", "--first-parent", "HEAD"];
    args.extend(not.as_deref());
    if locks {
        args.extend(["--", LOCK_DIR]);
    }
    Some(repo.text(&args).ok()?.lines().map(str::to_string).collect())
}

/// The lock closed by the nearest commit to HEAD since the base that closes
/// one (open in its first parent, closed in it), the first by path.
fn closed_since(repo: &Repo, base: Option<&str>) -> Option<String> {
    for commit in chain(repo, base, true)? {
        // A root commit, or one whose parent a shallow clone does not hold, closes nothing.
        let Some(parent) = repo.resolve(&format!("{commit}^1")).ok()? else { continue };
        let args = ["diff-tree", "-r", "--no-renames", "--name-only", "-z", &parent, &commit, "--", LOCK_DIR];
        let changed = repo.run(&args).ok()?;
        let mut paths: Vec<String> = changed.split(|b| *b == 0).map(text).filter(|p| p.ends_with(".json")).collect();
        paths.sort();
        for path in paths {
            let was = repo.read(&Snapshot::Commit(parent.clone()), &path).ok()?;
            let now = repo.read(&Snapshot::Commit(commit.clone()), &path).ok()?;
            let (Some(was), Some(now)) = (was, now) else { continue };
            if Lock::parse(&was).is_none_or(|lock| lock.is_open())
                && Lock::parse(&now).is_some_and(|lock| lock.state == State::Closed)
            {
                return Some(lock_id(&path));
            }
        }
    }
    None
}

/// Writes the result through a temporary file in its folder, renamed into
/// place; a folder or a link in the file's place is never replaced, and a
/// failure removes the temporary file and leaves the earlier result.
fn write(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    match path.symlink_metadata() {
        Ok(meta) if !meta.is_file() => return Err(std::io::Error::other("it is not a regular file")),
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(e),
        _ => {}
    }
    let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let temp = path.with_file_name(format!(".{name}.shipcraft-{}-{nanos}.tmp", std::process::id()));
    let mut file = fs::OpenOptions::new().write(true).create_new(true).open(&temp)?;
    let result = file.write_all(bytes).and_then(|()| file.sync_all()).and_then(|()| fs::rename(&temp, path));
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
}

/// The local time, RFC 3339 to the second with a numeric offset (never `Z`).
fn now() -> String {
    // SAFETY: `time` accepts a null pointer, and `localtime_r` fills the `tm` it is given.
    let tm = unsafe {
        let seconds = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&seconds, &mut tm);
        tm
    };
    let offset = tm.tm_gmtoff.abs();
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}{}{:02}:{:02}",
        tm.tm_year + 1900,
        tm.tm_mon + 1,
        tm.tm_mday,
        tm.tm_hour,
        tm.tm_min,
        tm.tm_sec.min(59),
        if tm.tm_gmtoff < 0 { '-' } else { '+' },
        offset / 3600,
        offset % 3600 / 60
    )
}

/// A result file's bytes as point 2 parses them: one JSON object with
/// `format` 1, the ten keys with their types, this phase and a full commit id.
fn parse_record(bytes: &[u8], phase: &str) -> Option<Record> {
    let value: serde_json::Value = serde_json::from_slice(bytes).ok()?;
    let record: Record = value.is_object().then(|| serde_json::from_value(value).ok())??;
    let valid = record.format == 1
        && record.phase == phase
        && ["ok", "wrong_test", "blocked"].contains(&record.result.as_str())
        && [40, 64].contains(&record.head.len())
        && record.head.bytes().all(|b| b.is_ascii_hexdigit());
    valid.then_some(record)
}

/// Point 2: `status`'s line for each phase with an entry at its result path,
/// red before green. It writes nothing and never fails.
pub fn status_lines(repo: &Repo) -> Vec<String> {
    let Some(folder) = repo.try_text(&["rev-parse", "--git-path", "shipcraft/phase"]) else { return Vec::new() };
    let head = repo.head().ok().flatten();
    let mut since_base = None;
    let mut lines = Vec::new();
    for phase in PHASES {
        let path = repo.path(&folder).join(format!("{phase}.json"));
        let meta = match path.symlink_metadata() {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
            meta => meta.ok(),
        };
        let record = meta.filter(|m| m.is_file()).and_then(|_| fs::read(&path).ok());
        let Some(record) = record.and_then(|bytes| parse_record(&bytes, phase)) else {
            lines.push(format!("shipcraft: phase {phase}: result file unreadable"));
            continue;
        };
        let saved = record.head.to_ascii_lowercase();
        // Fresh: HEAD itself, or one of its first-parent ancestors since the base.
        let fresh = head.as_deref() == Some(&saved)
            || since_base
                .get_or_insert_with(|| chain(repo, crate::unjudged::base(repo).as_deref(), false))
                .as_ref()
                .is_some_and(|chain| chain.contains(&saved));
        lines.push(format!(
            "shipcraft: phase {phase}: {} at {}{}",
            record.result.replace('_', "-"),
            &record.head[..12],
            if fresh { "" } else { " (stale: HEAD moved)" }
        ));
    }
    lines
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_syntax_takes_each_result_with_its_options_only() {
        let ok = |args: &[&str]| parse(args).is_some();
        assert!(ok(&["red", "--handoff", "-", "--result", "ok"]));
        assert!(ok(&["green", "--result", "blocked", "--reason", "why", "--handoff", "f"]));
        assert!(ok(&[
            "green",
            "--test",
            "a",
            "--result",
            "wrong-test",
            "--test",
            "a",
            "--reason",
            "r",
            "--handoff",
            "f"
        ]));
        assert!(ok(&[
            "green",
            "--result",
            "wrong-test",
            "--test",
            "a",
            "--reason",
            "r",
            "--interface",
            "i",
            "--handoff",
            "f"
        ]));
        for bad in [
            &[][..],
            &["blue", "--result", "ok", "--handoff", "f"],
            &["red", "--result", "ok"],
            &["red", "--result", "ok", "--handoff", "f", "--reason", "why"],
            &["red", "--result", "ok", "--handoff", "f", "--handoff", "f"],
            &["red", "--result", "blocked", "--handoff", "f"],
            &["red", "--result", "blocked", "--reason", " \t", "--handoff", "f"],
            &["red", "--result", "blocked", "--reason", "why", "--test", "a", "--handoff", "f"],
            &["green", "--result", "blocked", "--reason", "why", "--interface", "i", "--handoff", "f"],
            &["red", "--result", "wrong-test", "--test", "a", "--reason", "r", "--handoff", "f"],
            &["green", "--result", "wrong-test", "--reason", "r", "--handoff", "f"],
            &["green", "--result", "wrong-test", "--test", "a", "--handoff", "f"],
            &["green", "--result", "wrong_test", "--test", "a", "--reason", "r", "--handoff", "f"],
            &["red", "--result", "ok", "--handoff"],
        ] {
            assert!(!ok(bad), "{bad:?}");
        }
    }

    #[test]
    fn a_result_file_parses_by_its_keys_and_types_only() {
        let head = "a".repeat(40);
        let record = |phase: &str, result: &str, head: &str| {
            format!(
                r#"{{"at":"t","extra":1,"handoff":"h","interface":"","reason":"","tests":["x"],"lock":"","head":"{head}","result":"{result}","phase":"{phase}","format":1}}"#
            )
        };
        assert!(parse_record(record("red", "wrong_test", &head).as_bytes(), "red").is_some());
        assert!(parse_record(record("red", "ok", &"b".repeat(64)).as_bytes(), "red").is_some());
        for bad in [record("green", "ok", &head), record("red", "wrong-test", &head), record("red", "ok", &head[1..])] {
            assert!(parse_record(bad.as_bytes(), "red").is_none(), "{bad}");
        }
        assert!(parse_record(b"[1,\"red\"]", "red").is_none());
        assert!(parse_record(record("red", "ok", &head).replace("\"x\"", "1").as_bytes(), "red").is_none());
    }
}
