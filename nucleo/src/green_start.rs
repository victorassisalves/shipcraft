//! Item 163: `[roles] green_start`, where the GREEN session starts, read by
//! `init` and `status` only. The block and the GREEN brief gain a second form
//! of one line each; nothing is refused and no other command reads the key.

use crate::config::CONFIG_FILE;
use crate::git::Repo;

/// Point 2: the line's new start; today's text from `KEPT` to the line's end follows it.
const BLOCK_LINE: &str = r#"- The GREEN session starts beside the RED, not after it (this project sets `[roles] green_start = "beside-red"` in `.shipcraft.toml`; the exception to `only then implement` and to the same checkout above): once the change's setup is committed, the session the user talks to records that commit (the one the RED starts from) and starts the GREEN in a new worktree outside this checkout (`git worktree add --detach <path> <commit>`), given the change and the interface alone, never the RED's tests. The GREEN may prepare that worktree as the project does (install dependencies, build), never linking it to this checkout; it changes no submodule, commits nothing, and ends with a report of each reading it had to choose. The join waits until the GREEN session has ended, the RED commit is on this branch with the recorded commit as its parent, and this checkout has no other change; otherwise it stops, is told to the user, and the GREEN starts from the RED commit. The session lays the GREEN's work over the RED commit: in the GREEN's worktree, `git add -A`, then a look at what is staged, unstaging what is not part of the change (environments, build output, notes); then `git diff --cached --binary --no-renames <recorded commit> -- . ':(exclude,literal)<path>'` with one exclude for each key of `files` in the lock the RED commit added (`shipcraft status` names it under open locks; at those paths the RED's file stays), applied here with `git apply --3way` when it is not empty. A conflict at a path the lock does not list (a stub the RED committed, say) is left marked for the GREEN to resolve; a lock that cannot be read, a change in a submodule, or any other failure stops the join and is told to the user, with both checkouts kept. Then the GREEN (the same session where your tool can continue it, otherwise a new GREEN session given the change, the interface and its report), given the RED's report too, works in this checkout: it prepares this checkout as the project does (install, build), and where a reading of the RED's differs from its own, the locked tests decide; it may change anything the open lock does not protect (product code, dependencies and their lockfiles, config), never a locked file, runs the locked tests, then commits. Its worktree belongs to this change: once the GREEN's commit is on this branch and nothing left in the worktree is still needed (work the join dropped at a locked path included), remove it (`git worktree remove --force <path>`); otherwise keep it and tell the user. A GREEN that cannot be started beside the RED, one the user is given a command to start included, starts from the RED commit as without this setting. "#;
/// The block line point 2 replaces, and the part of it that stays.
const OLD_LINE: &str = "\n- The GREEN session starts from that commit";
const KEPT: &str = "A test it finds wrong is reported back with the reason.";
/// Point 4: the GREEN brief's line, the same in the three forms.
const BRIEF_LINE: &str = r#"- Start beside the RED (this project sets `[roles] green_start = "beside-red"`): in your own worktree at the commit the RED starts from, from the change and the interface your prompt fixes alone; read no test the RED writes, write down each reading you had to choose, and commit nothing. Once your work is laid over the RED commit, continue there with the lines below. If your prompt says you start from the RED commit, start there."#;
const OLD_BRIEF_LINE: &str = "- Start from the RED commit.\n";
/// Point 5: `status`'s line with `"beside-red"`.
pub const STATUS_LINE: &str = r#"shipcraft: green start: beside the RED ([roles] green_start = "beside-red")"#;
/// Point 4: the extra line after a `green.md` kept with the differs notice.
pub const BRIEF_KEPT: &str = r#"shipcraft: .shipcraft/briefs/green.md was not updated for [roles] green_start = "beside-red"; the AGENTS.md block wins where they disagree"#;

/// Point 1: whether the working tree's config sets `"beside-red"`, and the
/// line a value other than the two prints. A config that cannot be read, or
/// read as a TOML table with a `roles` table, reads `"after-red"` silently.
pub fn read(repo: &Repo) -> (bool, Option<String>) {
    let value = std::fs::read_to_string(repo.path(CONFIG_FILE))
        .ok()
        .and_then(|text| text.parse::<toml::Table>().ok())
        .and_then(|table| table.get("roles")?.as_table()?.get("green_start").cloned());
    match value {
        None => (false, None),
        Some(toml::Value::String(s)) if s == "after-red" => (false, None),
        Some(toml::Value::String(s)) if s == "beside-red" => (true, None),
        Some(other) => (false, Some(wrong(&other))),
    }
}

fn wrong(value: &toml::Value) -> String {
    format!(r#"shipcraft: [roles] green_start = {value} is not "after-red" or "beside-red"; read as "after-red""#)
}

/// Point 2: the machine form of `block` with its GREEN line replaced; item
/// 150's `variant` then puts it in a project's form.
pub(crate) fn beside_block(block: &str) -> String {
    let at = block.find(OLD_LINE).expect("the block has the GREEN line") + 1;
    let kept = at + block[at..].find(KEPT).expect("the GREEN line keeps its end");
    format!("{}{BLOCK_LINE}{}", &block[..at], &block[kept..])
}

/// Point 4: the GREEN brief's body with its first line replaced.
pub(crate) fn beside_brief(brief: &str) -> String {
    brief.replacen(OLD_BRIEF_LINE, &format!("{BRIEF_LINE}\n"), 1)
}

/// Point 4: `old` is `body` with a last line naming any version `<v>`
/// (non-empty, without `\n` or `-->`), after the blank line `init` writes.
pub(crate) fn stamped(old: &str, body: &str) -> bool {
    old.strip_prefix(body)
        .and_then(|rest| rest.strip_prefix("\n<!-- written by shipcraft "))
        .and_then(|rest| rest.strip_suffix(" -->\n"))
        .is_some_and(|v| !v.is_empty() && !v.contains('\n') && !v.contains("-->"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wrong_values_show_as_toml_writes_them() {
        let shown = |t: &str| wrong(t.parse::<toml::Table>().unwrap().get("v").unwrap());
        assert_eq!(
            shown(r#"v = "parallel""#),
            r#"shipcraft: [roles] green_start = "parallel" is not "after-red" or "beside-red"; read as "after-red""#
        );
        assert!(shown("v = true").contains("= true is not"));
        assert!(shown("v = 3").contains("= 3 is not"));
        assert!(shown("v = [1, 2]").contains("= [1, 2] is not"));
        assert!(shown(r#"v = { mode = "beside-red" }"#).contains(r#"= { mode = "beside-red" } is not"#));
    }

    #[test]
    fn stamped_takes_any_version_but_no_line_break_or_marker_end() {
        assert!(stamped("b\n\n<!-- written by shipcraft 2.86.0 -->\n", "b\n"));
        assert!(stamped("b\n\n<!-- written by shipcraft x -->\n", "b\n"));
        assert!(!stamped("b\n\n<!-- written by shipcraft  -->\n", "b\n"));
        assert!(!stamped("b\n\n<!-- written by shipcraft a\nb -->\n", "b\n"));
        assert!(!stamped("b\n\n<!-- written by shipcraft a --> -->\n", "b\n"));
        assert!(!stamped("b\n\n<!-- written by shipcraft 2.86.0 -->", "b\n"));
        assert!(!stamped("c\n\n<!-- written by shipcraft 2.86.0 -->\n", "b\n"));
    }
}
