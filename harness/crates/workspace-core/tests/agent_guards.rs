//! The guard files that make each coding assistant refuse a command that cannot be undone.
//!
//! One list is written three times, because Claude Code, Codex and `OpenCode` each read their own
//! format. These tests keep the three in agreement and keep `drift.yml` comparing them.

#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/checkout.rs"]
mod checkout;

use checkout::workspace_root;
use std::collections::BTreeSet;
use std::fs;

const CLAUDE: &str = ".claude/settings.json";
const CODEX: &str = ".codex/rules/git-safety.rules";
const OPENCODE: &str = "opencode.json";
const DRIFT: &str = ".github/workflows/drift.yml";

fn read(path: &str) -> String {
    fs::read_to_string(workspace_root().join(path))
        .unwrap_or_else(|error| panic!("{path} must exist: {error}"))
}

fn json(path: &str) -> serde_json::Value {
    serde_json::from_str(&read(path)).unwrap_or_else(|error| panic!("{path} must parse: {error}"))
}

/// The shell patterns Claude Code denies, without the `Bash(…)` wrapper.
fn claude_commands() -> BTreeSet<String> {
    json(CLAUDE)
        .pointer("/permissions/deny")
        .and_then(serde_json::Value::as_array)
        .expect("permissions.deny is a list")
        .iter()
        .filter_map(serde_json::Value::as_str)
        .filter_map(|rule| rule.strip_prefix("Bash(")?.strip_suffix(')'))
        .map(str::to_owned)
        .collect()
}

#[test]
fn claude_code_and_opencode_deny_the_same_commands() {
    let config = json(OPENCODE);
    let bash = config
        .pointer("/permission/bash")
        .and_then(serde_json::Value::as_object)
        .expect("permission.bash is a table");

    assert!(bash.values().all(|effect| effect == "deny"));
    assert_eq!(
        bash.keys().cloned().collect::<BTreeSet<_>>(),
        claude_commands()
    );
}

#[test]
fn every_codex_example_is_a_command_claude_code_denies() {
    let denied = claude_commands();
    let rules = read(CODEX);
    let examples = rules
        .lines()
        .filter_map(|line| line.trim().strip_prefix("match = ["))
        .flat_map(|line| line.split('"').skip(1).step_by(2))
        .collect::<Vec<_>>();

    assert!(examples.len() >= 10, "found only {examples:?}");
    for command in examples {
        assert!(
            denied.iter().any(|pattern| matches(pattern, command)),
            "`{command}` is forbidden for Codex and allowed for Claude Code"
        );
    }
}

#[test]
fn an_ordinary_push_and_a_task_branch_stay_allowed() {
    let denied = claude_commands();
    for command in [
        "git push origin main",
        "git push -u origin topic",
        "git branch -d topic",
        "git restore src/lib.rs",
        "git commit -m x",
        "rm -rf target",
    ] {
        assert!(
            !denied.iter().any(|pattern| matches(pattern, command)),
            "`{command}` is denied"
        );
    }
}

#[test]
fn the_drift_check_reads_and_compares_every_guard_file() {
    let drift = read(DRIFT);
    let compared = drift
        .split_once("# Identical everywhere, with no exceptions.")
        .and_then(|(_, rest)| rest.split_once("repos, \"the fleet\")"))
        .map(|(block, _)| block)
        .expect("drift.yml has the fleet-wide comparison");

    for path in [CLAUDE, CODEX, OPENCODE] {
        assert!(
            drift.contains(&format!(".path == \"{path}\"")),
            "drift.yml does not read {path}"
        );
        assert!(
            compared.contains(&format!("\"{path}\"")),
            "drift.yml does not compare {path}"
        );
    }
}

/// Claude Code's documented matching: `*` stands for any text, and a trailing ` *` that is the only
/// wildcard also matches the bare command.
fn matches(pattern: &str, command: &str) -> bool {
    if let Some(bare) = pattern.strip_suffix(" *")
        && !bare.contains('*')
        && bare == command
    {
        return true;
    }
    let mut parts = pattern.split('*');
    let Some(mut rest) = parts.next().and_then(|first| command.strip_prefix(first)) else {
        return false;
    };
    let mut wildcard = false;
    let mut last = "";
    for part in parts {
        wildcard = true;
        last = part;
        match rest.find(part) {
            Some(at) => rest = rest.get(at + part.len()..).unwrap_or_default(),
            None => return false,
        }
    }
    if wildcard {
        last.is_empty() || command.ends_with(last)
    } else {
        rest.is_empty()
    }
}
