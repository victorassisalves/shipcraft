//! Item 4: the executed review. A new agent session (codex, claude or gemini,
//! from `[roles] review`) reviews a commit in an isolated checkout, from a
//! brief built into the binary. It fails closed: anything but a well-formed
//! verdict on its first line is an error, never an approval, and the only
//! retry is a non-zero exit whose reason says `Please retry` (item 87).

use crate::config::Config;
use crate::fila;
use crate::git::{short, Repo, Snapshot, TempDir};
use crate::init::AGENTS;
use crate::medicao;
use crate::processo::{self, End};
use crate::refusal::{failed, Result};
use serde_json::json;
use std::fs::{self, File};
use std::os::unix::ffi::OsStrExt;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

const BRIEF: &str = include_str!("brief.md");
/// Item 63: the brief when the review comes after green CI at the same head.
const BRIEF_AFTER_CI: &str = include_str!("brief_after_ci.md");
const MAX_DIFF: usize = 400_000;
const MAX_BATTERY: usize = 200_000;
/// Item 87: the attempts in all, when each failure says `Please retry`.
const ATTEMPTS: u64 = 3;

pub struct Request<'a> {
    pub repo: &'a Repo,
    /// The base branch's config (item 1, rule 3).
    pub config: &'a Config,
    pub sha: String,
    pub base_sha: String,
    pub title: String,
    pub body: String,
    pub pr: Option<u64>,
    pub branch: String,
    /// Item 35: empty when there is no key; then it is not recorded.
    pub diff_sha256: String,
    /// Item 54: SHA-256 of title, NUL, body; empty when the text could not be read.
    pub text_sha256: String,
    /// Item 63: `shipcraft pr` reached the review after the CI gate passed at
    /// this head (local or GitHub CI). Chooses the brief that does not rerun
    /// the suite and is recorded as `after_green_ci`.
    pub after_green_ci: bool,
    /// Item 96: `shipcraft pr` started the review beside the GitHub CI wait
    /// (`[review] after = "push"`). Chooses the brief derived from item 63's,
    /// with CI running, and is recorded as `beside_ci`.
    pub beside_ci: bool,
}

pub enum Verdict {
    Approve,
    Changes,
    Error(String),
}

pub struct Review {
    pub verdict: Verdict,
    pub blocking: u64,
    pub text: String,
    pub agent: String,
    /// Item 87: a non-zero exit whose reason holds `Please retry`.
    retry: bool,
}

impl Review {
    pub fn state(&self) -> &'static str {
        match self.verdict {
            Verdict::Approve => "success",
            Verdict::Changes => "failure",
            Verdict::Error(_) => "error",
        }
    }

    pub fn description(&self) -> String {
        match &self.verdict {
            Verdict::Approve => format!("on this machine: APPROVE, Blocking 0 ({})", self.agent),
            Verdict::Changes => {
                format!("on this machine: CHANGES REQUESTED, Blocking {} ({})", self.blocking, self.agent)
            }
            Verdict::Error(why) => format!("on this machine: review error ({}): {why}", self.agent),
        }
    }
}

/// Item 87: every attempt takes its own slot and writes its own row, and the
/// wait between attempts holds no slot. The last attempt's outcome is the review's.
pub fn run(req: &Request) -> Result<Review> {
    let wait = req.config.revisao.retry_wait;
    let mut n = 1;
    loop {
        let review = attempt(req)?;
        if !review.retry || wait == 0 || n == ATTEMPTS {
            return Ok(review);
        }
        if let Verdict::Error(why) = &review.verdict {
            eprintln!("shipcraft: review attempt {n} of {ATTEMPTS} gave no verdict ({why}); trying again in {wait} s");
        }
        std::thread::sleep(Duration::from_secs(wait));
        n += 1;
    }
}

fn attempt(req: &Request) -> Result<Review> {
    let papel = &req.config.papeis.revisao;
    let agent = papel.agent.clone();
    let started = Instant::now();
    let review = if AGENTS.contains(&agent.as_str()) {
        let _slot = fila::enter(fila::slots(req.config), &format!("{} ({}, review)", req.repo.name(), req.branch))?;
        execute(req, &agent)?
    } else {
        Review {
            verdict: Verdict::Error(format!("[roles] review = \"{agent}\" is not codex, claude or gemini")),
            blocking: 0,
            text: String::new(),
            agent: agent.clone(),
            retry: false,
        }
    };
    let (resultado, codigo) = match &review.verdict {
        Verdict::Approve => ("passed", ""),
        Verdict::Changes => ("refused", "changes-requested"),
        Verdict::Error(_) => ("error", "reviewer-no-verdict"),
    };
    let mut row = json!({
        "layer": "review", "secs": medicao::seconds(started), "result": resultado, "code": codigo,
        "branch": req.branch, "commit": req.sha, "tokens": tokens(&review.text), "agent": agent, "pr": req.pr,
        "after_green_ci": req.after_green_ci, "beside_ci": req.beside_ci,
        "model": papel.model, "effort": papel.effort,
    });
    if !req.diff_sha256.is_empty() {
        row["diff_sha256"] = json!(req.diff_sha256);
    }
    if !req.text_sha256.is_empty() {
        row["text_sha256"] = json!(req.text_sha256);
    }
    // Item 102: every fresh row, when the key is set.
    if let Some(guide) = &req.config.revisao.guide {
        row["guide"] = json!(guide);
    }
    medicao::record(req.repo, row);
    Ok(review)
}

fn execute(req: &Request, agent: &str) -> Result<Review> {
    let repo = req.repo;
    let work = TempDir::new("shipcraft-revisao")?;
    let tree = work.path().join("arvore");
    let tree_s = tree.to_string_lossy().into_owned();
    repo.run(&["worktree", "add", "-q", "--detach", &tree_s, &req.sha])?;
    let brief_path = work.path().join("brief.md");
    fs::write(&brief_path, brief(req, &tree_s, &work.path().to_string_lossy())?)
        .map_err(|e| failed(format!("write the brief: {e}")))?;
    let last = work.path().join("ultima-mensagem.md");
    let (out, err) = (work.path().join("saida.txt"), work.path().join("erros.txt"));
    let file = |p: &std::path::Path| File::create(p).map_err(|e| failed(format!("create {}: {e}", p.display())));
    let prompt = format!(
        "Read the review brief in the file {} and follow it. Your final message is the review, and its first line is the verdict.",
        brief_path.display()
    );
    let mut cmd = Command::new(agent);
    // Item 64: the model and effort asked for, as separate arguments before
    // the prompt; neither when absent.
    let papel = &req.config.papeis.revisao;
    let mut chosen: Vec<String> = Vec::new();
    match agent {
        "codex" => {
            if let Some(model) = &papel.model {
                chosen.extend(["-m".to_string(), model.clone()]);
            }
            if let Some(effort) = &papel.effort {
                chosen.extend(["-c".to_string(), format!("model_reasoning_effort={effort}")]);
            }
        }
        "claude" => {
            if let Some(model) = &papel.model {
                chosen.extend(["--model".to_string(), model.clone()]);
            }
            if let Some(effort) = &papel.effort {
                chosen.extend(["--effort".to_string(), effort.clone()]);
            }
        }
        _ => {
            if let Some(model) = &papel.model {
                chosen.extend(["-m".to_string(), model.clone()]);
            }
        }
    }
    match agent {
        "codex" => cmd
            .args(["exec", "--skip-git-repo-check", "-C", &tree_s, "-s", "workspace-write"])
            .args(&chosen)
            .args(["--config", "sandbox_workspace_write.network_access=true", "-o", &last.to_string_lossy(), &prompt]),
        "claude" => cmd.args(["-p", "--permission-mode", "bypassPermissions"]).args(&chosen).arg(&prompt),
        _ => cmd.args(["--yolo"]).args(&chosen).args(["-p", &prompt]),
    };
    // Item 63, rule 4: the reviewer starts with no variable whose name begins
    // with the bytes `SHIPCRAFT_`; names are compared as raw OS bytes.
    for (name, _) in std::env::vars_os() {
        if name.as_bytes().starts_with(b"SHIPCRAFT_") {
            cmd.env_remove(&name);
        }
    }
    cmd.current_dir(&tree).stdin(Stdio::null()).stdout(file(&out)?).stderr(file(&err)?);
    let limit = req.config.revisao.tempo_max;
    let after = if req.beside_ci {
        format!("; CI is running at {}, so the suite is not rerun", short(&req.sha))
    } else if req.after_green_ci {
        format!("; CI is green at {}, so the suite is not rerun", short(&req.sha))
    } else {
        String::new()
    };
    eprintln!(
        "shipcraft: review by {agent} on this machine, in an isolated copy of {} (up to {limit} s){after}",
        short(&req.sha)
    );
    let end = processo::run(&mut cmd, limit);
    let _ = repo.run(&["worktree", "remove", "--force", &tree_s]);
    let _ = repo.run(&["worktree", "prune"]);
    let stdout = fs::read_to_string(&out).unwrap_or_default();
    let stderr = String::from_utf8_lossy(&fs::read(&err).unwrap_or_default()).into_owned();
    let final_message = fs::read_to_string(&last).unwrap_or_default();
    let text = if final_message.trim().is_empty() { stdout.clone() } else { final_message };
    let all = format!("{stdout}\n{stderr}");
    let mut retry = false;
    let (verdict, blocking) = match end {
        Err(e) => (Verdict::Error(format!("could not start the reviewer: {}", stop_text(e))), 0),
        Ok(End::TimedOut) => (Verdict::Error(format!("timed out ({limit} s, [review] timeout)")), 0),
        Ok(End::Exited(0)) => parse(&text, &req.sha),
        Ok(End::Exited(code)) => {
            let reason = exit_reason(&stderr);
            retry = reason.contains("Please retry");
            (Verdict::Error(format!("the reviewer exited with code {code}: {reason}")), 0)
        }
    };
    Ok(Review {
        verdict,
        blocking,
        text: format!("{}\n{}", text.trim_end(), token_line(&all)).trim_end().to_string(),
        agent: agent.to_string(),
        retry,
    })
}

/// Item 87: the last `ERROR:` line of the reviewer's stderr; without one, the
/// last line with an ASCII letter that is not the `tokens used` footer.
fn exit_reason(stderr: &str) -> &str {
    let mut lines = stderr.split('\n').map(str::trim_ascii).rev();
    let footer = |l: &str| l.get(.."tokens used".len()).is_some_and(|p| p.eq_ignore_ascii_case("tokens used"));
    lines
        .clone()
        .find(|l| l.starts_with("ERROR:"))
        .or_else(|| lines.find(|l| l.bytes().any(|b| b.is_ascii_alphabetic()) && !footer(l)))
        .unwrap_or("")
}

fn stop_text(stop: crate::refusal::Stop) -> String {
    match stop {
        crate::refusal::Stop::Failed(m) => m,
        crate::refusal::Stop::Refused(r) => r.to_string(),
    }
}

/// Item 4, rule 2: exactly `APPROVE at <sha>` or `CHANGES REQUESTED at <sha>`
/// on the very first line (the sha in full, or abbreviated to 7 or more
/// characters), and `Blocking: N` on the second. Anything else is an error.
fn parse(text: &str, sha: &str) -> (Verdict, u64) {
    let mut lines = text.lines().map(str::trim_end);
    let first = lines.next().unwrap_or("");
    let second = lines.next().unwrap_or("");
    let malformed = |line: &str| {
        let shown: String = line.chars().take(60).collect();
        (Verdict::Error(format!("malformed verdict: the first line is \"{shown}\"")), 0)
    };
    let (approve, at) = if let Some(at) = first.strip_prefix("APPROVE at ") {
        (true, at)
    } else if let Some(at) = first.strip_prefix("CHANGES REQUESTED at ") {
        (false, at)
    } else {
        return malformed(first);
    };
    if at.len() < 7 || !at.chars().all(|c| c.is_ascii_hexdigit()) {
        return malformed(first);
    }
    if !sha.starts_with(at) {
        return (Verdict::Error(format!("the verdict is for another commit ({at})")), 0);
    }
    let Some(blocking) = second.strip_prefix("Blocking: ").and_then(|n| n.parse::<u64>().ok()) else {
        return (Verdict::Error("malformed verdict: the second line is not \"Blocking: N\"".to_string()), 0);
    };
    match (approve, blocking) {
        (true, 0) => (Verdict::Approve, 0),
        (_, n) => (Verdict::Changes, n.max(1)),
    }
}

/// The tokens the reviewer reported ("tokens used: N", or N on the next line).
fn tokens(text: &str) -> Option<u64> {
    let at = text.rfind("tokens used")?;
    let digits: String = text[at + "tokens used".len()..]
        .chars()
        .skip_while(|c| *c == ':' || c.is_whitespace())
        .take_while(|c| c.is_ascii_digit() || *c == ',')
        .filter(char::is_ascii_digit)
        .collect();
    digits.parse().ok()
}

fn token_line(all: &str) -> String {
    tokens(all).map(|t| format!("\ntokens used: {t}")).unwrap_or_default()
}

fn brief(req: &Request, tree: &str, work: &str) -> Result<String> {
    let repo = req.repo;
    let diff = repo.text(&["diff", "--no-ext-diff", "--no-textconv", "--no-color", &req.base_sha, &req.sha])?;
    let mut spec = match &req.config.revisao.spec {
        Some(path) => match repo.read(&Snapshot::Commit(req.sha.clone()), path)? {
            Some(bytes) => format!("From `{path}`:\n\n{}", String::from_utf8_lossy(&bytes)),
            None => format!("`[review] spec` points at `{path}`, which is not in the head commit."),
        },
        None => {
            "The project names no spec (`[review] spec` in .shipcraft.toml): judge against the intent and the battery."
                .to_string()
        }
    };
    for path in spec_files(req)? {
        let Some(bytes) = repo.read(&Snapshot::Commit(req.sha.clone()), &path)? else {
            return Err(failed(format!("`{path}` is not in the head commit {}", req.sha)));
        };
        spec += &format!("\n\nFrom `{path}`:\n\n{}", String::from_utf8_lossy(&bytes));
    }
    let commands: Vec<String> = req
        .config
        .suites()
        .iter()
        .map(|s| {
            let raiz = crate::suite::shell_quote(s.shown_root());
            match &s.verifica {
                Some(check) => format!("(cd {raiz} && {check} && {})", s.comando),
                None => format!("(cd {raiz} && {})", s.comando),
            }
        })
        .collect();
    let what = match req.pr {
        Some(n) => format!("pull request #{n}"),
        None => format!("the branch {} (before its pull request)", req.branch),
    };
    let body = if req.body.trim().is_empty() { "(the PR has no body)".to_string() } else { req.body.clone() };
    let beside;
    let template = if req.beside_ci {
        beside = brief_beside_ci();
        beside.as_str()
    } else if req.after_green_ci {
        BRIEF_AFTER_CI
    } else {
        BRIEF
    };
    let battery = battery(req)?;
    let fill = |template: &str| {
        template
            .replace("{{WHAT}}", &what)
            .replace("{{PROJECT}}", &repo.name())
            .replace("{{TITLE}}", &req.title)
            .replace("{{SHA}}", &req.sha)
            .replace("{{SHORT}}", short(&req.sha))
            .replace("{{BASE_SHA}}", &req.base_sha)
            .replace("{{TREE}}", tree)
            .replace("{{WORK}}", work)
            .replace("{{COMMANDS}}", &commands.join("\n"))
            .replace("{{MINUTES}}", &(req.config.revisao.tempo_max / 60).max(1).to_string())
            .replace("{{BODY}}", &body)
            .replace("{{SPEC}}", &spec)
            .replace("{{BATTERY}}", &battery)
            .replace("{{DIFF}}", &cap(&diff, MAX_DIFF))
    };
    // Item 102: with the key absent, the brief is built as before.
    Ok(match &req.config.revisao.guide {
        Some(path) => {
            crate::review_guide::insert(template, &crate::review_guide::section(repo, &req.base_sha, path), fill)
        }
        None => fill(template),
    })
}

/// Item 161: the files the diff touches that match `[review] spec_files`, are
/// a regular file at the head and are not `[review] spec`, in bytewise order.
fn spec_files(req: &Request) -> Result<Vec<String>> {
    let globs = &req.config.revisao.spec_files;
    if globs.is_empty() {
        return Ok(Vec::new());
    }
    let repo = req.repo;
    let spec = req.config.revisao.spec.as_deref();
    let is_spec = |p: &str| spec.is_some_and(|s| p == s || s.strip_prefix("./") == Some(p));
    let names = repo.run(&["diff", "--name-only", "--no-renames", "-z", &req.base_sha, &req.sha])?;
    let mut paths = Vec::new();
    for name in names.split(|b| *b == 0).filter(|n| !n.is_empty()) {
        let Ok(path) = std::str::from_utf8(name) else { continue };
        if is_spec(path) || !globs.iter().any(|g| crate::glob::matches(g, path)) {
            continue;
        }
        let out = repo.run(&["ls-tree", "-z", &req.sha, "--", path])?;
        let mut mode = None;
        for record in out.split(|b| *b == 0).filter(|r| !r.is_empty()) {
            let parsed = record.iter().position(|b| *b == b'\t').and_then(|tab| {
                let head = std::str::from_utf8(&record[..tab]).ok()?;
                let mut parts = head.split(' ');
                let (m, _kind, _oid) = (parts.next()?, parts.next()?, parts.next()?);
                parts.next().is_none().then_some((m, &record[tab + 1..]))
            });
            let Some((m, entry)) = parsed else {
                return Err(failed(format!("`git ls-tree -z {} -- {path}` printed an entry it cannot read", req.sha)));
            };
            if entry == path.as_bytes() {
                mode = Some(m.to_string());
            }
        }
        if matches!(mode.as_deref(), Some("100644" | "100755")) {
            paths.push(path.to_string());
        }
    }
    paths.sort();
    Ok(paths)
}

/// Item 96: item 63's brief after green CI with exactly four changes in the
/// template, before anything is inserted, for a review beside running CI.
fn brief_beside_ci() -> String {
    BRIEF_AFTER_CI
        .replacen("CI is green at this commit ({{SHORT}})", "CI is running at this commit ({{SHORT}})", 1)
        .replacen("CI already ran them", "CI runs them", 1)
        .replacen(
            "CI is green at this commit and the suite is CI's job",
            "CI is running at this commit and the suite is CI's job",
            1,
        )
        .replacen("The suite: not rerun (CI green at {{SHORT}})", "The suite: not rerun (CI running at {{SHORT}})", 1)
}

/// The test files of the head commit, whole up to a cap; past it, by name.
fn battery(req: &Request) -> Result<String> {
    let files = req.repo.text(&["ls-tree", "-r", "--name-only", &req.sha])?;
    let mut text = String::new();
    let mut left = Vec::new();
    for path in files.lines().filter(|p| req.config.is_test_file(p)) {
        let bytes = req.repo.read(&Snapshot::Commit(req.sha.clone()), path)?.unwrap_or_default();
        if text.len() + bytes.len() > MAX_BATTERY {
            left.push(path);
            continue;
        }
        text += &format!("### `{path}`\n\n```\n{}\n```\n\n", String::from_utf8_lossy(&bytes).trim_end());
    }
    if !left.is_empty() {
        text += &format!("Also in the battery (read them in the checkout): {}\n", left.join(", "));
    }
    Ok(if text.is_empty() { "(no test files)".to_string() } else { text })
}

fn cap(text: &str, max: usize) -> String {
    if text.len() <= max {
        return text.to_string();
    }
    let mut end = max;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    format!("{}\n... (cut at {max} bytes: read the rest with git diff in the checkout)", &text[..end])
}
