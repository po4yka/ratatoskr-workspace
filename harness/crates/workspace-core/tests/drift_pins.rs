//! The pin step of `.github/workflows/drift.yml`: every reference to a workspace reusable workflow,
//! in every repository, must pin a commit at which the called file is the blob it is on `main`.
//! The Python block between the markers runs here against synthetic inputs, as in
//! `release_artifact_check.rs`.

#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/checkout.rs"]
mod checkout;

use checkout::workspace_root;
use std::fmt::Write as _;
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};

const WORKFLOW: &str = ".github/workflows/drift.yml";
const BEGIN: &str = "# BEGIN drift-pins";
const END: &str = "# END drift-pins";
const WS: &str = "ratatoskr-workspace";
const MAIN_BLOB: &str = "b1";
const OLD_BLOB: &str = "b0";
const CURRENT: &str = "cccccccccccccccccccccccccccccccccccccccc";
const OLDER_SAME: &str = "dddddddddddddddddddddddddddddddddddddddd";
const STALE: &str = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
const UNREADABLE: &str = "ffffffffffffffffffffffffffffffffffffffff";
const WRAPPERS: [(&str, &str); 5] = [
    ("fleet.yml", "fleet"),
    ("zizmor.yml", "zizmor"),
    ("openspec.yml", "openspec"),
    ("advisories.yml", "advisories"),
    ("dependabot-automerge.yml", "dependabot-automerge"),
];

static NEXT: AtomicU64 = AtomicU64::new(1);

/// The workflow text and the Python block between the markers, with the YAML indentation removed.
fn workflow() -> String {
    let path = workspace_root().join(WORKFLOW);
    fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("{} must exist: {error}", path.display()))
}

fn pin_script() -> String {
    let source = workflow();
    let lines = source.lines().collect::<Vec<_>>();
    let begin = lines
        .iter()
        .position(|line| line.trim() == BEGIN)
        .unwrap_or_else(|| panic!("{WORKFLOW} has no `{BEGIN}` line"));
    let end = lines
        .iter()
        .position(|line| line.trim() == END)
        .unwrap_or_else(|| panic!("{WORKFLOW} has no `{END}` line"));
    let block = lines
        .get(begin + 1..end)
        .expect("the block lies between the markers");
    let indent = block
        .iter()
        .filter(|line| !line.trim().is_empty())
        .map(|line| line.len() - line.trim_start().len())
        .min()
        .unwrap_or(0);
    block
        .iter()
        .map(|line| line.get(indent..).unwrap_or(""))
        .collect::<Vec<_>>()
        .join("\n")
}

/// A fleet of reference rows: the workspace's five wrappers, plus `extra` rows.
struct Inputs {
    refs: Vec<[String; 4]>,
}

impl Inputs {
    fn current_fleet() -> Self {
        let mut refs = Vec::new();
        for repository in [WS, "ratatoskr-platform"] {
            for (file, reusable) in WRAPPERS {
                refs.push(reference(repository, file, reusable, CURRENT));
            }
        }
        Self { refs }
    }

    fn with(mut self, row: [String; 4]) -> Self {
        self.refs.push(row);
        self
    }

    fn without(mut self, repository: &str, file: &str) -> Self {
        let file = format!(".github/workflows/{file}");
        self.refs
            .retain(|row| !(row[0] == repository && row[1] == file));
        self
    }

    /// Runs the pin block in a scratch directory and returns one problem per output line.
    fn run(&self) -> Vec<String> {
        let directory = scratch();
        let mut trees = String::new();
        let mut pins = String::new();
        for reusable in WRAPPERS
            .map(|(_, reusable)| reusable)
            .iter()
            .chain(&["release-artifact"])
        {
            let path = format!(".github/workflows/reusable-{reusable}.yml");
            writeln!(trees, "{WS}\t{path}\t100644\t{MAIN_BLOB}").expect("write to a String");
            writeln!(pins, "{path}\t{CURRENT}\t{MAIN_BLOB}").expect("write to a String");
            writeln!(pins, "{path}\t{OLDER_SAME}\t{MAIN_BLOB}").expect("write to a String");
            writeln!(pins, "{path}\t{STALE}\t{OLD_BLOB}").expect("write to a String");
            writeln!(pins, "{path}\t{UNREADABLE}\tunreadable").expect("write to a String");
        }
        let refs = self
            .refs
            .iter()
            .map(|row| row.join("\t") + "\n")
            .collect::<String>();
        fs::write(directory.join("trees.tsv"), trees).expect("write trees.tsv");
        fs::write(directory.join("pins.tsv"), pins).expect("write pins.tsv");
        fs::write(directory.join("refs.tsv"), refs).expect("write refs.tsv");
        let output = Command::new("python3")
            .arg("-c")
            .arg(pin_script())
            .current_dir(&directory)
            .output()
            .expect("run python3");
        let _ = fs::remove_dir_all(&directory);
        assert!(
            output.status.success(),
            "the pin block failed to run: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        String::from_utf8(output.stdout)
            .expect("UTF-8 output")
            .lines()
            .filter(|line| !line.trim().is_empty())
            .map(str::to_owned)
            .collect()
    }
}

fn reference(repository: &str, file: &str, reusable: &str, sha: &str) -> [String; 4] {
    [
        repository.to_owned(),
        format!(".github/workflows/{file}"),
        format!(".github/workflows/reusable-{reusable}.yml"),
        sha.to_owned(),
    ]
}

fn scratch() -> PathBuf {
    let directory = std::env::temp_dir().join(format!(
        "ratatoskr-drift-pins-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed)
    ));
    fs::create_dir_all(&directory).expect("create scratch directory");
    directory
}

#[test]
fn a_stale_release_artifact_caller_fails_and_names_it() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-sites",
            "ci.yml",
            "release-artifact",
            STALE,
        ))
        .run();

    assert_eq!(problems.len(), 1, "{problems:?}");
    let problem = problems.first().expect("one problem");
    for part in [
        "ratatoskr-sites",
        ".github/workflows/ci.yml",
        ".github/workflows/reusable-release-artifact.yml",
        STALE.get(..12).expect("a 40-hex SHA"),
    ] {
        assert!(problem.contains(part), "`{part}` missing from: {problem}");
    }
}

#[test]
fn a_stale_pin_names_the_repin_command() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-platform",
            "ci.yml",
            "release-artifact",
            STALE,
        ))
        .run();

    let problem = problems.first().expect("one problem");
    assert!(problem.contains("./ws fleet repin"), "{problem}");
}

#[test]
fn current_pins_in_every_repository_pass() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-sites",
            "ci.yml",
            "release-artifact",
            OLDER_SAME,
        ))
        .with(reference(
            "ratatoskr-x",
            "ci.yml",
            "release-artifact",
            CURRENT,
        ))
        .run();

    assert!(problems.is_empty(), "{problems:?}");
}

#[test]
fn drift_runs_on_a_push_that_changes_a_reusable_workflow() {
    let source = workflow();
    let triggers = source
        .split_once("\non:\n")
        .and_then(|(_, rest)| rest.split_once("\npermissions:"))
        .map(|(triggers, _)| triggers)
        .expect("drift.yml has an `on:` block before `permissions:`");

    for expected in [
        "push:",
        "branches: [main]",
        "- \".github/workflows/reusable-*.yml\"",
        "schedule:",
        "workflow_dispatch:",
    ] {
        assert!(
            triggers.contains(expected),
            "`{expected}` missing from:\n{triggers}"
        );
    }
}

#[test]
fn a_pin_that_cannot_be_read_is_reported_as_unreadable() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-sites",
            "ci.yml",
            "release-artifact",
            UNREADABLE,
        ))
        .run();

    assert_eq!(problems.len(), 1, "{problems:?}");
    let problem = problems.first().expect("one problem");
    assert!(problem.contains("could not be read"), "{problem}");
    assert!(
        !problem.contains("ws fleet repin"),
        "a re-pin does not fix a failed read: {problem}"
    );
}

#[test]
fn a_reference_to_a_workflow_main_no_longer_has_is_reported() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-sites",
            "ci.yml",
            "retired",
            UNREADABLE,
        ))
        .run();

    assert_eq!(problems.len(), 1, "{problems:?}");
    assert!(
        problems
            .first()
            .expect("one problem")
            .contains("reusable-retired.yml"),
        "{problems:?}"
    );
}

#[test]
fn a_pin_that_is_not_a_full_sha_is_reported() {
    let problems = Inputs::current_fleet()
        .with(reference(
            "ratatoskr-sites",
            "ci.yml",
            "release-artifact",
            "main",
        ))
        .run();

    assert_eq!(problems.len(), 1, "{problems:?}");
    assert!(
        problems
            .first()
            .expect("one problem")
            .contains("not a full 40-hex commit"),
        "{problems:?}"
    );
}

#[test]
fn fewer_than_five_workspace_wrapper_pins_fail() {
    let problems = Inputs::current_fleet().without(WS, "advisories.yml").run();

    assert_eq!(problems.len(), 1, "{problems:?}");
    assert!(
        problems.first().expect("one problem").contains("only 4"),
        "{problems:?}"
    );
}
