//! shipcraft, the Shipcraft v2 core (docs/spec.md).
//!
//! It guarantees that the GREEN cannot make the suite pass by changing, deleting
//! or skipping the tests the RED locked, nor the config that says how they run;
//! and that every PR goes through the CI and an executed review before the merge.

mod cargo_map;
mod check;
mod ci;
mod config;
mod contract;
mod deps;
mod docs;
mod escapes;
mod export;
mod export_block;
mod fecha;
mod fila;
mod findings;
mod forma;
mod gh;
mod git;
mod glob;
mod green_start;
mod init;
mod init_briefs;
mod init_hooks;
mod init_husky;
mod init_msg;
mod init_probe;
mod init_tool;
mod init_try;
mod install;
mod inv;
mod jest_files;
mod jsonc;
mod junit;
mod lang;
mod load_failure;
mod lock;
mod marca;
mod medicao;
mod merge;
mod narrow;
mod origin;
mod origin_repo;
mod output;
mod pr;
mod processo;
mod pytest_config;
mod python_env;
mod red;
mod refusal;
mod relatorio;
mod relatorio_gh;
mod review_guide;
mod revisao;
mod size_block;
mod suite;
mod suite_empty;
mod tsbuild;
mod uninstall;
mod unjudged;
mod vitest_files;

use git::Repo;
use refusal::{Result, Stop};
use std::process::ExitCode;
use std::time::Instant;

const USAGE: &str =
    "usage: shipcraft --version | shipcraft init [--lang python|node|go] [--github]
     | shipcraft init --lang other --command <cmd> --glob <glob>... [--github]
     | shipcraft red [--redo | --replace --reason <text>] [--base <ref>] [--all] [--fix [--reported-at <time>] [--fixes-release <tag>]]
     | shipcraft check [--commit-msg <file>] | shipcraft close
     | shipcraft ci --base <ref> [--pr] | shipcraft export --base <ref> <branch>
     | shipcraft pr [--title <t>] [--body <file>] [--merge] | shipcraft review [--pr <n>]
     | shipcraft merge <pr> [--no-review \"<reason>\"] | shipcraft status | shipcraft report [--json] [--since <tag>] [--github] | shipcraft report --findings [--json] [--since <pr>]
     | shipcraft escape add --from <text> --repro <path> --class <text> [--found-on <rev>] | shipcraft escape close <n> (--suite <path> --test <name> | --lint <rule> | --contract <file> --section <section> | --item-logic <reason>) | shipcraft report --escapes [--json]
     | shipcraft uninstall [--dry-run]";

fn main() -> ExitCode {
    // Item 22.2: the lists reach only the hook's suite, never a value inherited;
    // item 165: nor the step, which only a suite command gets.
    for var in suite::LIST_VARS.into_iter().chain([suite::STEP_VAR]) {
        std::env::remove_var(var);
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    inv::read();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(Stop::Refused(refusal)) => {
            eprintln!("{refusal}");
            ExitCode::from(1)
        }
        Err(Stop::Failed(message)) => {
            eprintln!("shipcraft: error: {message}");
            ExitCode::from(2)
        }
    }
}

fn run(args: &[&str]) -> Result<()> {
    match args {
        ["init", rest @ ..] => {
            // Item 67: syntax first (exit 2): `--lang` and `--command` once each, every
            // flag with a value, and a value that starts with `--` is a missing one.
            let mut options = init::Options::default();
            let mut rest = rest.iter();
            while let Some(arg) = rest.next() {
                let mut value = || match rest.next() {
                    Some(v) if !v.starts_with("--") => Ok(*v),
                    _ => Err(invalid(args)),
                };
                match *arg {
                    "--lang" if options.lang.is_none() => options.lang = Some(value()?),
                    "--command" if options.command.is_none() => options.command = Some(value()?),
                    "--glob" => options.globs.push(value()?),
                    "--github" => options.github = true,
                    _ => return Err(invalid(args)),
                }
            }
            init::run(&init::open()?, &options)
        }
        ["red", rest @ ..] => {
            // Item 55: each option once, in any order; item 60: `--redo` takes the others too.
            // Item 75: `--fix`, and `--reported-at` and `--fixes-release` only with it,
            // never with `--redo`; each value in its grammar (item 105: a tag name).
            // Item 159: `--replace` with `--reason <text>` (one line, not blank, at
            // most 300 bytes), both only together, never with `--redo`.
            let (mut redo, mut all, mut base) = (false, false, None);
            let (mut fix, mut reported_at, mut fixes_release) = (false, None, None);
            let (mut replace, mut reason) = (false, None);
            let mut rest = rest.iter();
            while let Some(arg) = rest.next() {
                match *arg {
                    "--redo" if !redo => redo = true,
                    "--replace" if !replace => replace = true,
                    "--reason" if reason.is_none() => {
                        reason = Some(*rest.next().filter(|v| lock::valid_reason(v)).ok_or_else(|| invalid(args))?)
                    }
                    "--all" if !all => all = true,
                    "--base" if base.is_none() => base = Some(*rest.next().ok_or_else(|| invalid(args))?),
                    "--fix" if !fix => fix = true,
                    "--reported-at" if reported_at.is_none() => {
                        reported_at = Some(rest.next().filter(|v| lock::valid_time(v)).ok_or_else(|| invalid(args))?)
                    }
                    "--fixes-release" if fixes_release.is_none() => {
                        fixes_release = Some(rest.next().filter(|v| lock::tag_name(v)).ok_or_else(|| invalid(args))?)
                    }
                    _ => return Err(invalid(args)),
                }
            }
            if (redo && (fix || reported_at.is_some() || fixes_release.is_some()))
                || (!fix && (reported_at.is_some() || fixes_release.is_some()))
                || (redo && replace)
                || (replace != reason.is_some())
            {
                return Err(invalid(args));
            }
            // Item 105: the selection check, right after the arguments parse and
            // before anything else `red` does: no row, nothing read but the
            // `[report]` table, nothing written.
            if let Some(tag) = fixes_release {
                red::exit_unless_release_name(tag);
            }
            let fix = lock::Fix {
                kind: if fix { lock::Kind::Fix } else { lock::Kind::Feature },
                reported_at: reported_at.map(|v| v.to_string()),
                fixes_release: fixes_release.map(|v| v.to_string()),
            };
            // Item 38: a lock written, or a refusal, is a row.
            let started = Instant::now();
            let repo = Repo::open()?;
            output::capture(&repo, "red");
            let mut chosen = None;
            if redo {
                // Item 46: every redo is a `red` row with `redo: true` and HEAD's lock id.
                let (mut path, mut dropped, mut left) = (None, None, None);
                let result = red::redo(&repo, base, all, &mut path, &mut dropped, &mut chosen, &mut left);
                let mut row = medicao::row(&repo, "red", started, &result);
                row["redo"] = true.into();
                if let Some(path) = &path {
                    row["lock"] = medicao::lock_id(path).into();
                }
                if let Some(dropped) = dropped {
                    row["rerun_dropped"] = dropped.into();
                }
                // Item 81: only when the lock was written.
                if let Some(left) = &left {
                    left.record(&mut row);
                }
                if let Some(chosen) = &chosen {
                    chosen.record(&mut row);
                }
                medicao::record(&repo, row);
                return result;
            }
            let fields = [
                ("kind", serde_json::Value::from(fix.kind.as_str())),
                ("reported_at", fix.reported_at.clone().into()),
                ("fixes_release", fix.fixes_release.clone().into()),
            ];
            let mut abandoned = None;
            let result = match reason {
                Some(reason) => red::replace_red(&repo, base, all, fix, reason, &mut abandoned, &mut chosen),
                None => red::run(&repo, base, all, fix, &mut chosen),
            };
            let mut row = medicao::row(&repo, "red", started, &result);
            // Item 159: a replace row, with the old lock's id once HEAD's lock is known.
            if replace {
                row["replace"] = true.into();
            }
            if let Some(path) = &abandoned {
                row["abandoned"] = medicao::lock_id(path).into();
            }
            // Item 75: every non-redo row carries the fix fields.
            for (key, value) in fields {
                row[key] = value;
            }
            if let Ok((path, dropped, left)) = &result {
                row["lock"] = medicao::lock_id(path).into();
                // Item 53: how many cases the second run did not lock.
                row["rerun_dropped"] = (*dropped).into();
                // Item 81: the cases left out, or null when the base tree was unread.
                left.record(&mut row);
            }
            // Item 55: how the first run was chosen, once it was decided.
            if let Some(chosen) = &chosen {
                chosen.record(&mut row);
            }
            medicao::record(&repo, row);
            result.map(drop)
        }
        ["check"] => measured("hook", |repo, _| check::run(repo, false)),
        // The git hook passes the message file, which is ignored.
        ["check", "--commit-msg", ..] => measured("hook", |repo, _| check::run(repo, true)),
        ["close"] => {
            fecha::run();
            Ok(())
        }
        // Item 40: only `--pr` allows the docs-only path.
        ["ci", "--base", base] => measured("ci", |repo, row| ci::run(repo, base, false, row)),
        ["ci", "--base", base, "--pr"] => measured("ci", |repo, row| ci::run(repo, base, true, row)),
        // Item 135: `--base <ref>` and one branch, in either order; no row.
        ["export", rest @ ..] => {
            let (mut base, mut branch) = (None, None);
            let mut rest = rest.iter();
            while let Some(arg) = rest.next() {
                match *arg {
                    "--base" if base.is_none() => {
                        base = Some(*rest.next().filter(|v| !v.starts_with("--")).ok_or_else(|| invalid(args))?)
                    }
                    v if !v.starts_with("--") && branch.is_none() => branch = Some(v),
                    _ => return Err(invalid(args)),
                }
            }
            match (base, branch) {
                (Some(base), Some(branch)) => export::run(base, branch),
                _ => Err(invalid(args)),
            }
        }
        ["pr", rest @ ..] => {
            // Item 110: `--merge` once, with no value, in an option position;
            // `--title` and `--body` still take the next argument whatever it is.
            let (mut title, mut body, mut merge) = (None, None, false);
            let mut rest = rest.iter();
            while let Some(arg) = rest.next() {
                match *arg {
                    "--title" => title = Some(*rest.next().ok_or_else(|| invalid(args))?),
                    "--body" => body = Some(*rest.next().ok_or_else(|| invalid(args))?),
                    "--merge" if !merge => merge = true,
                    _ => return Err(invalid(args)),
                }
            }
            pr::pr(&Repo::open()?, title, body, merge)
        }
        ["review"] => pr::local(&Repo::open()?),
        ["review", "--pr", n] => pr::of_pr(&Repo::open()?, n),
        ["merge", n] => merge::merge(&Repo::open()?, n, None),
        ["merge", n, "--no-review", motivo] => merge::merge(&Repo::open()?, n, Some(motivo)),
        ["status"] => merge::status(&Repo::open()?),
        // Item 143: no row, as `init`.
        ["uninstall"] => uninstall::run(false),
        ["uninstall", "--dry-run"] => uninstall::run(true),
        // Item 164: no row, no hook, no `gh` call.
        ["escape", rest @ ..] => escapes::run(escapes::parse(rest).ok_or_else(|| invalid(args))?),
        // Item 38: reads the run log; item 76: and git, read-only; item 79: and
        // GitHub through `gh` with `--github` only. Syntax first (exit 2, before
        // any git or `gh` call): `--json`, `--since <tag>` and `--github` once each.
        // Item 99: `--since`'s grammar is the release selection's, read from
        // `[report]` without git. Item 121: `--findings`, with `--since <pr>`
        // (a PR number, `[report]` not read) and never with `--github`. Item
        // 125: or a merge id in merge mode (relatorio checks it after git).
        ["report", rest @ ..] => {
            let (mut as_json, mut since, mut github, mut findings) = (false, None, false, false);
            let mut escapes = false;
            let mut rest = rest.iter();
            while let Some(arg) = rest.next() {
                match *arg {
                    "--json" if !as_json => as_json = true,
                    "--github" if !github => github = true,
                    "--findings" if !findings => findings = true,
                    "--escapes" if !escapes => escapes = true,
                    "--since" if since.is_none() => since = Some(*rest.next().ok_or_else(|| invalid(args))?),
                    _ => return Err(invalid(args)),
                }
            }
            // Item 164: `--escapes` takes only `--json`.
            if escapes {
                if findings || github || since.is_some() {
                    return Err(invalid(args));
                }
                return escapes::report(as_json);
            }
            if findings {
                let pr = since.map(|v| findings::since(v).ok_or_else(|| invalid(args))).transpose()?;
                if github {
                    return Err(invalid(args));
                }
                return findings::run(as_json, pr);
            }
            let prepared = relatorio::Prepared::read();
            if since.is_some_and(|tag| !prepared.since_grammar(tag)) {
                return Err(invalid(args));
            }
            relatorio::run(prepared, as_json, since, github, || invalid(args))
        }
        // Item 23: records no row, as `init`.
        // Item 21.1: any folder, no repository nor .shipcraft.toml needed.
        ["--version"] => {
            println!("{}", version_line());
            setup_hint();
            Ok(())
        }
        [] | ["help" | "-h" | "--help"] => {
            println!("{USAGE}");
            setup_hint();
            Ok(())
        }
        _ => Err(invalid(args)),
    }
}

fn version_line() -> String {
    format!("shipcraft {} ({})", config::VERSION, env!("SHIPCRAFT_COMMIT"))
}

/// Items 61 and 69: inside a git work tree whose root has no `.shipcraft.toml`
/// (lstat not-found only), one stderr line says `init` is the required next step;
/// it reads no config.
fn setup_hint() {
    let Ok(cwd) = std::env::current_dir() else { return };
    let Ok(out) = git::git_in(&cwd, &["rev-parse", "--show-toplevel"]) else { return };
    // The root's own bytes, less the one newline git ends it with.
    let root = out.stdout.strip_suffix(b"\n").unwrap_or(&out.stdout);
    if !out.status.success() || root.is_empty() {
        return;
    }
    let root = <std::ffi::OsStr as std::os::unix::ffi::OsStrExt>::from_bytes(root);
    if std::path::Path::new(root)
        .join(config::CONFIG_FILE)
        .symlink_metadata()
        .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
    {
        let root = std::path::Path::new(root);
        eprintln!(
            "shipcraft: next step (required): run `{}` at the repository root to set up Shipcraft; until init runs, Shipcraft checks none of your commits; if init refuses, follow its Next line",
            init_command(root)
        );
    }
}

/// Item 69: the one `init` command the hint names, by item 131's shared rule.
fn init_command(root: &std::path::Path) -> String {
    format!("{} init", init::invocation(root, &init::install_at(root)))
}

fn invalid(args: &[&str]) -> Stop {
    refusal::failed(format!("invalid arguments: {}; {USAGE}", args.join(" ")))
}

/// Runs a hook or CI command and records it in the measurement (item 10);
/// a CI row says whether the PR was docs only (item 40) and whether the suite
/// was left to the GitHub checks (item 62).
fn measured(camada: &str, command: impl FnOnce(&Repo, &mut medicao::CiRow) -> Result<()>) -> Result<()> {
    let started = Instant::now();
    let repo = Repo::open()?;
    let lock = (camada == "hook").then(|| medicao::open_lock(&repo));
    if camada == "hook" || camada == "ci" {
        output::capture(&repo, camada);
    }
    let mut ci = medicao::CiRow::default();
    let result = command(&repo, &mut ci);
    // Item 141: the tree the hook judged, from the effective index after any
    // lock the hook wrote; "" when git cannot write it.
    let hook = lock.map(|lock| (lock, unjudged::index_tree(&repo)));
    medicao::layer(&repo, camada, started, &result, (camada == "ci").then_some(ci), hook);
    result
}

#[cfg(test)]
mod tests {
    #[test]
    fn version_line_is_numeric_version_and_commit() {
        let line = super::version_line();
        let (version, commit) = line["shipcraft ".len()..].split_once(" (").unwrap();
        let parts: Vec<&str> = version.split('.').collect();
        assert_eq!(parts.len(), 3, "{line}");
        assert!(parts.iter().all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit())), "{line}");
        let commit = commit.strip_suffix(')').unwrap();
        assert!(commit == "no-git" || (commit.len() == 12 && commit.bytes().all(|b| b.is_ascii_hexdigit())), "{line}");
    }
}
