//! Item 167: a Node workspace whose root vitest config names no project governs
//! its packages only when they run from the root. After item 71's probe, `init`
//! runs up to three test files of each such suite from the root, then, when that
//! does not settle it, inside the package, and converts the suite to
//! `vitest run ./<dir>/` at the root when only that works or both do. A package
//! with its own vite config is tried inside first, and converts only when no
//! test runs there; one with its own vitest config never converts.

use crate::init_probe::{self, literal, stop, word, Entry};
use crate::junit::{case_id, Outcome, Report};
use crate::lang::Profile;
use crate::suite::shell_quote;
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{ErrorKind, Read};
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[cfg(test)]
mod tests;

const LIMIT: Duration = Duration::from_secs(60);
const SAMPLE: usize = 3;
/// The words by which `shipcraft` recognizes another runner in a command, which
/// would now hold the folder.
const RUNNERS: [&str; 4] = ["pytest", "gotestsum", "go test", "jest"];
const UNHANDLED: &str = "vitest unhandled errors";
const NOT_STARTED: &str = "could not start";
const PASSED: &str = "a command passed its 60 s";

/// What point 2's table gives a suite.
#[derive(Debug, PartialEq)]
pub(crate) enum Verdict {
    /// The root form; `own_vite` when the suite's own vite config stops applying.
    Converts {
        own_vite: bool,
    },
    /// Today's form, with no new line.
    Keeps,
    RunsNoTest,
    /// Today's form, with why it was not tried.
    NotTried(String),
}

/// The config nearer than the root's that vitest reads inside the suite (point 1).
#[derive(Clone, Copy, Debug, PartialEq)]
enum Nearer {
    None,
    /// An app's build config, which often says nothing about tests.
    Vite,
    Vitest,
}

/// What a try says (point 1).
#[derive(Debug, PartialEq)]
enum Said {
    Green,
    Red,
    NoTest,
    Unknown(String),
}

/// The root step (point 2).
#[derive(Debug, PartialEq)]
enum Step {
    Barred,
    Said(Said),
}

/// Tries the vitest suites the answer lists files of, in suite order, and gives each its
/// verdict by its place in `suites`. Empty when the answer names a project or
/// lists nothing: then no command runs.
pub(crate) fn run(
    root: &Path,
    base: &Path,
    suites: &[(String, String, Profile)],
    entries: &[Entry],
) -> BTreeMap<usize, Verdict> {
    let mut verdicts = BTreeMap::new();
    if entries.iter().any(|e| !e.name.is_empty()) {
        return verdicts;
    }
    let mut tried = Vec::new();
    for (i, (_, dir, profile)) in suites.iter().enumerate() {
        if profile.runner != "vitest" || matches!(dir.as_str(), "." | "") {
            continue;
        }
        let mine = init_probe::belonging(base, dir, entries);
        if !mine.is_empty() {
            tried.push((i, dir, profile, mine));
        }
    }
    if tried.is_empty() {
        return verdicts;
    }
    println!(
        "shipcraft: trying up to {SAMPLE} test files of each of {} suite(s) before saying ready; this can take a minute",
        tried.len()
    );
    let mut runner = Runner { limit: LIMIT, passed: false };
    for (i, dir, profile, mine) in tried {
        let sample = sample(&base.join(dir), &mine);
        let (folder, command) = (root.join(dir), profile.command.as_str());
        let verdict = match nearer_config(root, dir) {
            Nearer::Vite => {
                let inside = runner.attempt(&folder, command, &sample);
                decide_own_vite(inside, || root_step(&mut runner, root, dir, command, &mine, &sample))
            }
            // From the root its config would be ignored.
            Nearer::Vitest => decide(Step::Barred, || runner.attempt(&folder, command, &sample)),
            Nearer::None => {
                let step = root_step(&mut runner, root, dir, command, &mine, &sample);
                decide(step, || runner.attempt(&folder, command, &sample))
            }
        };
        verdicts.insert(i, verdict);
    }
    verdicts
}

/// Which of item 71's names is in `dir` or in a folder between it and the root,
/// whatever holds it; a vitest name anywhere comes before a vite one. A name
/// that cannot be read counts (rule 17).
fn nearer_config(root: &Path, dir: &str) -> Nearer {
    let folders = Path::new(dir).ancestors().filter(|folder| !folder.as_os_str().is_empty());
    let mut found = Nearer::None;
    for path in folders.flat_map(|folder| init_probe::config_names().map(move |name| root.join(folder).join(name))) {
        if path.symlink_metadata().is_err_and(|e| e.kind() == ErrorKind::NotFound) {
            continue;
        }
        if path.file_stem().is_some_and(|stem| stem == "vite.config") {
            found = Nearer::Vite;
        } else {
            return Nearer::Vitest;
        }
    }
    found
}

/// The suite's first files, in byte order of the answer's text, each file once.
/// Vitest runs every file whose path contains the text it gets, ignoring case,
/// so a file is left out when its path from `folder` is part of another's.
fn sample<'a>(folder: &Path, mine: &[&'a Entry]) -> Vec<&'a Entry> {
    let key = |e: &Entry| e.file.strip_prefix(folder).unwrap_or(&e.file).to_string_lossy().to_lowercase();
    let keys: Vec<String> = mine.iter().map(|e| key(e)).collect();
    let alone = |e: &&Entry| {
        let own = key(e);
        !keys.iter().any(|other| other.len() > own.len() && other.contains(&own))
    };
    let mut sorted = mine.to_vec();
    sorted.sort_by(|a, b| a.text.cmp(&b.text));
    let mut seen = BTreeSet::new();
    sorted.into_iter().filter(|e| seen.insert(&e.file)).filter(alone).take(SAMPLE).collect()
}

/// A folder the converted form cannot hold: a glob would not read it
/// literally, or its command would read as another runner's.
fn barred(dir: &str) -> bool {
    !literal(dir) || RUNNERS.iter().any(|runner| dir.contains(runner))
}

/// `./<dir>/`, which vitest matches against each file's path from the root.
pub(crate) fn folder_arg(dir: &str) -> String {
    format!("./{dir}/")
}

fn root_step(runner: &mut Runner, root: &Path, dir: &str, command: &str, mine: &[&Entry], sample: &[&Entry]) -> Step {
    if barred(dir) {
        return Step::Barred;
    }
    let listed = match runner.list(root, dir) {
        Ok(listed) => listed,
        Err(how) => return Step::Said(Said::Unknown(how)),
    };
    let files = |entries: &mut dyn Iterator<Item = &Entry>| entries.map(|e| e.file.clone()).collect::<BTreeSet<_>>();
    if files(&mut listed.iter()) != files(&mut mine.iter().copied()) {
        return Step::Barred;
    }
    Step::Said(runner.attempt(root, command, sample))
}

/// Point 2's first table; `inside` runs only when the root step does not settle it.
fn decide(step: Step, inside: impl FnOnce() -> Said) -> Verdict {
    match step {
        Step::Said(Said::Green) => Verdict::Converts { own_vite: false },
        Step::Said(Said::Unknown(how)) => Verdict::NotTried(how),
        Step::Said(Said::Red) => match inside() {
            Said::Green => Verdict::Keeps,
            Said::Red | Said::NoTest | Said::Unknown(_) => Verdict::Converts { own_vite: false },
        },
        Step::Said(Said::NoTest) | Step::Barred => match inside() {
            Said::Green | Said::Red => Verdict::Keeps,
            Said::NoTest => Verdict::RunsNoTest,
            Said::Unknown(how) => Verdict::NotTried(how),
        },
    }
}

/// Point 2's second table, for a suite with its own vite config; `step` runs
/// only when no test ran inside.
fn decide_own_vite(inside: Said, step: impl FnOnce() -> Step) -> Verdict {
    match inside {
        Said::Green | Said::Red => Verdict::Keeps,
        Said::Unknown(how) => Verdict::NotTried(how),
        Said::NoTest => match step() {
            Step::Said(Said::Green) => Verdict::Converts { own_vite: true },
            Step::Said(Said::Red | Said::NoTest) | Step::Barred => Verdict::RunsNoTest,
            Step::Said(Said::Unknown(how)) => Verdict::NotTried(how),
        },
    }
}

/// What a report says of the sample it ran; None is a missing one.
fn classify(xml: Option<&str>, sample: &[&Entry]) -> Said {
    let Some((report, names)) = xml.and_then(Report::parse_named) else { return Said::NoTest };
    if names.is_empty() {
        return Said::NoTest;
    }
    if report.is_green() {
        return Said::Green;
    }
    let groups = report.group_failures();
    let test = |(classname, name): &(String, String)| {
        let id = case_id(classname, name);
        report.outcome(&id) != Some(Outcome::Skipped)
            && classname != UNHANDLED
            && !sample.iter().any(|e| names_file(name, e))
            && !groups.contains(&id)
    };
    if names.iter().any(test) {
        Said::Red
    } else {
        Said::NoTest
    }
}

/// Whether a case's name is the file's path, or its end after a `/`: how vitest
/// reports a file that did not load or holds no test, from whatever folder.
fn names_file(name: &str, entry: &Entry) -> bool {
    let ends = |path: &str| path == name || path.strip_suffix(name).is_some_and(|rest| rest.ends_with('/'));
    !name.is_empty() && (ends(&entry.text) || ends(&entry.file.to_string_lossy()))
}

/// How a command of this item ended.
#[derive(Debug, PartialEq)]
enum End {
    /// It could not be started, or waited for.
    NotStarted,
    Signal(i32),
    Passed,
    Exited(i32),
}

impl End {
    /// The exit code, or why the command says nothing.
    fn code(self) -> Result<i32, String> {
        match self {
            End::NotStarted => Err(NOT_STARTED.to_string()),
            End::Signal(signal) => Err(format!("was stopped by signal {signal}")),
            End::Passed => Err(PASSED.to_string()),
            End::Exited(code) => Ok(code),
        }
    }
}

/// Runs this item's commands: once one passes the limit, no later one starts.
struct Runner {
    limit: Duration,
    passed: bool,
}

impl Runner {
    /// The files `./<dir>/` selects from the root, read as item 71 reads its
    /// probe's answer; the error is the `<how>` of the *not tried* line.
    fn list(&mut self, root: &Path, dir: &str) -> Result<Vec<Entry>, String> {
        let mut command = Command::new("npx");
        command.args(["--no", "--", "vitest", "list", &folder_arg(dir), "--filesOnly", "--json"]).current_dir(root);
        let (end, stdout) = self.run(&mut command, true);
        let how = match (end.code()?, stdout) {
            (0, Some(bytes)) => match init_probe::parse(&bytes) {
                Some(entries) => return Ok(entries),
                None => "printed no file list".to_string(),
            },
            (0, None) => "could not be read".to_string(),
            (code, _) => format!("exited {code}"),
        };
        Err(format!("`vitest list` {how}"))
    }

    /// A try: the suite's command on the sample, in `folder`.
    fn attempt(&mut self, folder: &Path, command: &str, sample: &[&Entry]) -> Said {
        let report = report_path();
        let mut line = command.replace("{junit}", &shell_quote(&report.to_string_lossy()));
        for entry in sample {
            line.push(' ');
            line.push_str(&shell_quote(&entry.text));
        }
        let (end, _) = self.run(Command::new("sh").arg("-c").arg(line).current_dir(folder), false);
        let said = match end.code() {
            Ok(_) => classify(fs::read_to_string(&report).ok().as_deref(), sample),
            Err(how) => Said::Unknown(how),
        };
        let _ = fs::remove_file(&report);
        said
    }

    /// Runs `command` in its own process group until the process started here
    /// ends, whatever its descendants do, then kills what is left of the group.
    /// With `read`, also its stdout, None when reading it failed.
    fn run(&mut self, command: &mut Command, read: bool) -> (End, Option<Vec<u8>>) {
        if self.passed {
            return (End::Passed, None);
        }
        // No missing snapshot is written, and vitest never watches.
        command.env("CI", "1").stdin(Stdio::null()).stderr(Stdio::null()).process_group(0);
        command.stdout(if read { Stdio::piped() } else { Stdio::null() });
        let Ok(mut child) = command.spawn() else { return (End::NotStarted, None) };
        let started = Instant::now();
        let output = child.stdout.take().map(Output::of);
        let status = loop {
            match child.try_wait() {
                Ok(Some(status)) => break status,
                Ok(None) => {}
                Err(_) => {
                    stop(&mut child);
                    return (End::NotStarted, None);
                }
            }
            if started.elapsed() >= self.limit {
                stop(&mut child);
                self.passed = true;
                return (End::Passed, None);
            }
            thread::sleep(Duration::from_millis(20));
        };
        // Its leader is reaped: an error here is a group with nothing left to stop.
        let _ = crate::processo::kill_group(child.id());
        let end = match (status.code(), status.signal()) {
            (Some(code), _) => End::Exited(code),
            (None, Some(signal)) => End::Signal(signal),
            (None, None) => End::NotStarted,
        };
        (end, output.and_then(Output::finish))
    }
}

/// A command's stdout, read while it runs.
struct Output {
    bytes: Arc<Mutex<Vec<u8>>>,
    /// Whether the stream was read to its end.
    ended: mpsc::Receiver<bool>,
}

impl Output {
    fn of(mut stdout: std::process::ChildStdout) -> Output {
        let bytes = Arc::new(Mutex::new(Vec::new()));
        let (sender, ended) = mpsc::channel();
        let kept = Arc::clone(&bytes);
        thread::spawn(move || {
            let mut buf = [0u8; 8192];
            let ok = loop {
                match stdout.read(&mut buf) {
                    Ok(0) => break true,
                    Ok(n) => kept.lock().unwrap_or_else(|e| e.into_inner()).extend_from_slice(&buf[..n]),
                    Err(e) if e.kind() == ErrorKind::Interrupted => {}
                    Err(_) => break false,
                }
            };
            let _ = sender.send(ok);
        });
        Output { bytes, ended }
    }

    /// What the command wrote. A process that left its group may still hold
    /// the stream open: a moment, not forever.
    fn finish(self) -> Option<Vec<u8>> {
        match self.ended.recv_timeout(Duration::from_secs(2)) {
            Ok(true) | Err(RecvTimeoutError::Timeout) => {
                Some(std::mem::take(&mut *self.bytes.lock().unwrap_or_else(|e| e.into_inner())))
            }
            Ok(false) | Err(RecvTimeoutError::Disconnected) => None,
        }
    }
}

/// A new name in the temporary folder, absolute: a try runs in another folder.
fn report_path() -> PathBuf {
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0);
    let path = std::env::temp_dir().join(format!("shipcraft-try-{}-{nanos}.xml", std::process::id()));
    std::path::absolute(&path).unwrap_or(path)
}

/// The converted suite's argument, right after `vitest run`.
pub(crate) fn run_arg(dir: &str) -> String {
    word(folder_arg(dir))
}
