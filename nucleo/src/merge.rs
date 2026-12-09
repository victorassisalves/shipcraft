//! Item 5: `shipcraft merge <pr> [--no-review "<reason>"]`, the merge gate, and
//! `shipcraft status`, which says how protected the default branch really is.

use crate::config::{Camada, Config};
use crate::gh;
use crate::git::{short, Repo, Snapshot};
use crate::lock::lock_files;
use crate::medicao;
use crate::refusal::{refuse, Result};
use serde_json::json;
use std::time::Instant;

/// The text that marks a PR merged with `--no-review` (read back by `shipcraft ci`, item 5.5).
pub const SEM_REVISAO_MARK: &str = "shipcraft merge --no-review";

pub fn merge(repo: &Repo, number: &str, sem_revisao: Option<&str>) -> Result<()> {
    let started = Instant::now();
    if sem_revisao.is_some_and(|m| m.trim().is_empty()) {
        return refuse(
            "no-review-without-reason",
            "--no-review has no reason",
            "merging without review is a recorded exception: the reason goes in the PR and measurements",
            format!("give the reason: shipcraft merge {number} --no-review \"<reason>\""),
        );
    }
    crate::origin::check_merge(repo)?; // item 130
    crate::origin_repo::pin(repo)?; // item 144
    let pr = gh::json(repo, &["pr", "view", number, "--json", "number,state,headRefOid,headRefName,baseRefName"])?;
    let field = |k: &str| pr[k].as_str().unwrap_or_default().to_string();
    let (head, base) = (field("headRefOid"), field("baseRefName"));
    if field("state") != "OPEN" {
        return refuse(
            "pr-not-open",
            format!("PR #{number} is not open ({})", field("state")),
            "shipcraft merge only brings an open PR into the base",
            "check the PR number (gh pr list) and try again",
        );
    }
    repo.run(&["fetch", "-q", "origin", &format!("+refs/heads/{base}:refs/remotes/origin/{base}")])?;
    let config = Config::of_base_told(repo, &base)?;
    let (ci, revisao) = config.camadas()?;
    let statuses = gh::statuses(repo, &head)?;
    let state = |context: &str| statuses.get(context).map_or("no status", |(s, _)| s.as_str());
    if ci != Camada::Desligado && state("shipcraft/ci") != "success" {
        return refuse(
            "merge-without-ci",
            format!(
                "PR #{number} has no successful shipcraft/ci at its HEAD ({}): {}",
                short(&head),
                state("shipcraft/ci")
            ),
            "merging requires green CI on the latest PR commit; --no-review waives review, never CI",
            "run shipcraft pr on the PR branch to run CI and publish the status, then try again",
        );
    }
    // Item 62: then each suite check, in config order; `--no-review` never waives one.
    for name in &config.execucao.suite_checks {
        let check = gh::check(repo, &head, name);
        if check != gh::Check::Green {
            return refuse(
                "merge-without-ci",
                format!("PR #{number} has no green check {name} at its HEAD ({}): {}", short(&head), check.word()),
                "merging requires the project's suite green on the latest PR commit",
                format!("wait for the check or fix what failed, then run `shipcraft merge {number}` again"),
            );
        }
    }
    if revisao != Camada::Desligado && sem_revisao.is_none() && state("shipcraft/review") != "success" {
        return refuse(
            "merge-without-review",
            format!(
                "PR #{number} has no successful shipcraft/review at its HEAD ({}): {}",
                short(&head),
                state("shipcraft/review")
            ),
            "merging requires an approved review on the latest PR commit",
            format!(
                "run shipcraft pr (or shipcraft review --pr {number}) and fix what the review requests; if it cannot run, use --no-review \"<reason>\""
            ),
        );
    }
    let pr_number = pr["number"].as_u64().unwrap_or(0);
    if let Some(motivo) = sem_revisao {
        gh::comment(
            repo,
            pr_number,
            &format!("**{SEM_REVISAO_MARK}:** {motivo}\n\nThis merge landed without an executed review; the reason stays here and in measurements."),
        )?;
    }
    // Item 38: the locks the PR delivers, from its own diff, read before the
    // merge moves the base; best effort, as all measuring.
    if repo.resolve(&format!("{head}^{{commit}}")).ok().flatten().is_none() {
        let _ = repo.run(&["fetch", "-q", "origin", &format!("refs/pull/{pr_number}/head")]);
    }
    let locks = medicao::locks_changed(repo, &format!("origin/{base}"), &head);
    // Item 42: the base's config says how; a squash takes GitHub's own title and body.
    // Item 62: pinned to the head the gate read, so a PR that moved is not merged.
    let method = if config.execucao.merge == "squash" { "squash" } else { "merge" };
    gh::must(repo, &["pr", "merge", number, &format!("--{method}"), "--match-head-commit", &head])?;
    medicao::record(
        repo,
        json!({"layer": "merge", "secs": medicao::seconds(started), "result": "passed",
               "code": if sem_revisao.is_some() { "no-review" } else { "" }, "reason": sem_revisao,
               "pr": pr_number, "branch": field("headRefName"), "commit": head,
               "base": base, "default_branch": repo.default_branch(), "locks": locks, "method": method}),
    );
    println!(
        "shipcraft: PR #{number} merged into {base}{}.",
        if sem_revisao.is_some() { " without review (reason in the PR)" } else { "" }
    );
    // Item 85: advice only; shipcraft reads nothing and deletes nothing here.
    println!("shipcraft: clean up what this change created (worktree, temp folders, servers you started).");
    Ok(())
}

pub fn status(repo: &Repo) -> Result<()> {
    // Item 146: every line status prints, routed to the project's invocation.
    macro_rules! say { ($($t:tt)*) => { println!("{}", crate::inv::route(&format!($($t)*))) }; }
    let base = repo.default_branch();
    let config = Config::load(repo)?;
    say!("shipcraft: branch {}", repo.branch());
    let layer = |value: &str| match value {
        "local" => "local (on this machine)".to_string(),
        other => other.to_string(),
    };
    // Item 62: the suite checks, when CI leaves the suite to them.
    let ci = match config.execucao.suite_checks.as_slice() {
        [] => layer(&config.execucao.ci),
        names => format!("{} (suite in GitHub checks: {})", layer(&config.execucao.ci), names.join(", ")),
    };
    // Item 73: review off names no agent.
    let review_off = config.execucao.revisao == "off";
    if review_off {
        say!("shipcraft: layers: ci {ci}; review off");
    } else {
        say!(
            "shipcraft: layers: ci {}; review {} (agent {})",
            ci,
            layer(&config.execucao.revisao),
            config.papeis.revisao.agent
        );
    }
    // Item 64: the roles, right after the layers line.
    let unset = || "not set (the session that starts the RED and GREEN chooses)".to_string();
    say!(
        "shipcraft: roles: red {}; green {}; review {}",
        config.papeis.red.as_ref().map_or_else(unset, |p| p.shown()),
        config.papeis.green.as_ref().map_or_else(unset, |p| p.shown()),
        if review_off { "off".to_string() } else { config.papeis.revisao.shown() }
    );
    // Item 163: right after the roles line, read after `Config::load`.
    let (beside, wrong) = crate::green_start::read(repo);
    if beside {
        say!("{}", crate::green_start::STATUS_LINE);
    }
    // Printed as is: `<value>` is the project's own text, never routed (item 146).
    wrong.iter().for_each(|line| println!("{line}"));
    say!("{}", crate::init::hook_status(repo));
    say!("{}", crate::init::agents_block_status(repo, beside));
    let open: Vec<String> = lock_files(repo, &Snapshot::Tree)?
        .into_iter()
        .filter(|(_, bytes)| crate::lock::Lock::parse(bytes).is_none_or(|l| l.is_open()))
        .map(|(path, _)| path)
        .collect();
    say!("shipcraft: open locks: {}", if open.is_empty() { "none".to_string() } else { open.join(", ") });
    // Item 134: a bare python3 beside the project's venv (read-only).
    crate::python_env::status_lines(repo, &config).iter().for_each(|line| say!("{line}"));
    // Item 141: the branch's commits with a lock open that the hook did not judge.
    crate::unjudged::status_line(repo).iter().for_each(|line| say!("{line}"));
    if let Some(line) = export_line(repo, &base) {
        say!("{line}");
    }
    let path = format!("repos/{{owner}}/{{repo}}/branches/{base}/protection");
    let line = match gh::ask(repo, &["api", &path]) {
        Ok(out) => {
            let value: serde_json::Value = serde_json::from_str(&out).unwrap_or_default();
            let contexts = &value["required_status_checks"]["contexts"];
            let has = |c: &str| contexts.as_array().is_some_and(|l| l.iter().any(|x| x == c));
            if has("shipcraft/ci") && has("shipcraft/review") {
                format!("shipcraft: branch protection on {base}: GitHub requires shipcraft/ci and shipcraft/review")
            } else {
                format!("shipcraft: branch protection on {base}, but GitHub does not require shipcraft/ci and shipcraft/review: `shipcraft merge` is the gate")
            }
        }
        Err(e) => protection_unread(&e, &base),
    };
    say!("{line}");
    Ok(())
}

/// Item 142: the line naming `export` when `origin/<base>` resolves to a
/// commit whose root tree has neither config file; None on any failure.
fn export_line(repo: &Repo, base: &str) -> Option<String> {
    let commit = repo.resolve(&format!("refs/remotes/origin/{base}")).ok()??;
    let root = repo.run(&["ls-tree", "-z", "--name-only", "--full-tree", &commit]).ok()?;
    let mut names = root.split(|b| *b == 0);
    if names.any(|n| n == b".shipcraft.toml" || n == b".sc2.toml") {
        return None;
    }
    Some(format!("shipcraft: origin/{base} has no .shipcraft.toml: if this project does not use Shipcraft, make the branch for its PR with `shipcraft export --base origin/{base} <new branch>` once the lock is closed"))
}

/// Item 136: the protection line for a failed call; only GitHub's own words
/// prove there is no protection, never a local failure's text (item 151).
fn protection_unread(failure: &gh::Failure, base: &str) -> String {
    let answer = match failure {
        gh::Failure::Answer(e) => e.as_str(),
        gh::Failure::Local(_) => "",
    };
    let e = failure.to_string();
    if answer.contains("Upgrade to GitHub Pro") {
        "shipcraft: this repository has no branch protection (GitHub free plan): `shipcraft merge` is the gate"
            .to_string()
    } else if answer.contains("Branch not protected") {
        format!("shipcraft: {base} has no branch protection: `shipcraft merge` is the gate")
    } else if answer.contains("HTTP 404") {
        format!("shipcraft: could not read branch protection on {base} (GitHub answers 404 when this account is not an admin of the repository, so protection may exist): use `shipcraft merge` as the gate")
    } else {
        format!(
            "shipcraft: could not read branch protection ({}): use `shipcraft merge` as the gate",
            e.lines().next().unwrap_or("")
        )
    }
}

#[cfg(test)]
mod tests {
    use super::protection_unread;
    use crate::gh::Failure;

    #[test]
    fn a_local_failure_never_reads_as_github_words() {
        for words in ["Upgrade to GitHub Pro", "Branch not protected", "HTTP 404"] {
            let e = format!("could not read origin's repository: `git remote get-url origin` failed: fatal: bad config line 1 in file {words}\nmore");
            assert_eq!(
                protection_unread(&Failure::Local(e), "trunk"),
                format!("shipcraft: could not read branch protection (could not read origin's repository: `git remote get-url origin` failed: fatal: bad config line 1 in file {words}): use `shipcraft merge` as the gate")
            );
        }
    }

    #[test]
    fn only_github_words_prove_no_protection() {
        let line = |e: &str| protection_unread(&Failure::Answer(e.to_string()), "trunk");
        assert!(line("gh: Upgrade to GitHub Pro (HTTP 403)").contains("(GitHub free plan)"));
        assert!(line("gh: Branch not protected (HTTP 404)").starts_with("shipcraft: trunk has no branch protection"));
        assert!(line("gh: Not Found (HTTP 404) {\"status\":\"404\"}")
            .starts_with("shipcraft: could not read branch protection on trunk (GitHub answers 404"));
        assert_eq!(
            line("gh: Must have admin rights to Repository. (HTTP 403)\nmore"),
            "shipcraft: could not read branch protection (gh: Must have admin rights to Repository. (HTTP 403)): use `shipcraft merge` as the gate"
        );
    }
}
