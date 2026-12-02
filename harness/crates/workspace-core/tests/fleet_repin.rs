//! `ws fleet repin`: every reference to a workspace reusable workflow in a checkout is raised to one
//! target commit, and nothing else changes. Each test builds a throwaway workspace and product
//! checkouts as real Git repositories.

#![allow(clippy::expect_used, clippy::panic)]

use std::fs;
use std::path::{Path, PathBuf};
use workspace_core::{RepinChange, fleet_repin};

#[path = "support/repin.rs"]
mod repin_support;

use repin_support::{Fleet, OLD_PIN, WRAPPERS, ci, commit, git, publish, read, wrapper, write};

fn change(file: &str, reusable: &str, old: &str, new: &str) -> RepinChange {
    RepinChange {
        file: format!(".github/workflows/{file}"),
        workflow: format!(".github/workflows/reusable-{reusable}.yml"),
        old: old.to_owned(),
        new: new.to_owned(),
    }
}

#[test]
fn raises_every_workspace_reference_and_nothing_else() {
    let fleet = Fleet::new();
    let product = fleet.product("product", OLD_PIN);

    let report = fleet_repin(&fleet.workspace, std::slice::from_ref(&product), None)
        .expect("repin succeeds");

    assert_eq!(report.target, fleet.pinned);
    assert_eq!(
        read(&product, ".github/workflows/fleet.yml"),
        wrapper("fleet", &fleet.pinned, false)
    );
    assert_eq!(
        read(&product, ".github/workflows/ci.yml"),
        ci(&fleet.pinned),
        "the release-artifact call is raised and the site-bundle call is left alone"
    );
    let changes = &report.checkouts.first().expect("one checkout").changes;
    assert!(changes.contains(&change("fleet.yml", "fleet", OLD_PIN, &fleet.pinned)));
    assert!(changes.contains(&change(
        "ci.yml",
        "release-artifact",
        OLD_PIN,
        &fleet.pinned
    )));
    assert_eq!(
        changes.len(),
        6,
        "five wrappers and one ci.yml call: {changes:?}"
    );
}

#[test]
fn a_current_checkout_is_reported_and_not_written() {
    let fleet = Fleet::new();
    let product = fleet.product("product", &fleet.pinned);
    let ci = product.join(".github/workflows/ci.yml");
    let before = fs::metadata(&ci)
        .expect("ci.yml")
        .modified()
        .expect("mtime");
    std::thread::sleep(std::time::Duration::from_millis(20));

    let report = fleet_repin(&fleet.workspace, std::slice::from_ref(&product), None)
        .expect("repin succeeds");

    assert!(
        report
            .checkouts
            .first()
            .expect("one checkout")
            .changes
            .is_empty(),
        "nothing to change: {report:?}"
    );
    let after = fs::metadata(&ci)
        .expect("ci.yml")
        .modified()
        .expect("mtime");
    assert_eq!(before, after, "a current file is not rewritten");
    assert_eq!(git(&product, &["status", "--porcelain"]), "");
}

#[test]
fn the_checkout_is_left_uncommitted() {
    let fleet = Fleet::new();
    let product = fleet.product("product", OLD_PIN);
    let head = git(&product, &["rev-parse", "HEAD"]);

    fleet_repin(&fleet.workspace, std::slice::from_ref(&product), None).expect("repin succeeds");

    assert_eq!(
        git(&product, &["rev-parse", "HEAD"]),
        head,
        "nothing is committed"
    );
    let status = git(&product, &["status", "--porcelain"]);
    assert!(status.contains(" M .github/workflows/ci.yml"), "{status}");
    assert!(
        status.contains(" M .github/workflows/fleet.yml"),
        "{status}"
    );
}

/// Changes `reusable-zizmor.yml` in the workspace, commits and publishes it, and returns the commit.
fn change_zizmor(fleet: &Fleet) -> String {
    write(
        &fleet.workspace,
        ".github/workflows/reusable-zizmor.yml",
        "name: reusable zizmor\non: workflow_call\n# a changed check\n",
    );
    let sha = commit(&fleet.workspace, "change zizmor");
    publish(&fleet.workspace);
    sha
}

/// Every file of every given checkout, so a test can assert a refused run wrote nothing.
fn snapshot(checkouts: &[&Path]) -> Vec<(PathBuf, String)> {
    let mut files = Vec::new();
    for checkout in checkouts {
        let directory = checkout.join(".github/workflows");
        let mut names = fs::read_dir(&directory)
            .expect("workflow directory")
            .map(|entry| entry.expect("entry").path())
            .collect::<Vec<_>>();
        names.sort();
        for path in names {
            let text = fs::read_to_string(&path).expect("read workflow");
            files.push((path, text));
        }
    }
    files
}

#[test]
fn the_workspace_raises_its_own_wrappers_to_head() {
    let fleet = Fleet::new();
    let changed = change_zizmor(&fleet);

    let report = fleet_repin(
        &fleet.workspace,
        std::slice::from_ref(&fleet.workspace),
        Some("HEAD"),
    )
    .expect("the workspace re-pins itself");

    assert_eq!(report.target, changed);
    for (file, reusable) in WRAPPERS {
        assert_eq!(
            read(&fleet.workspace, &format!(".github/workflows/{file}")),
            wrapper(reusable, &changed, file == "advisories.yml"),
        );
    }
    commit(&fleet.workspace, "re-pin the wrappers");
    publish(&fleet.workspace);
    let product = fleet.product("product", &fleet.pinned);

    let report = fleet_repin(&fleet.workspace, std::slice::from_ref(&product), None)
        .expect("repin succeeds");

    assert_eq!(
        report.target, changed,
        "the default target is the workspace wrappers' pin"
    );
    assert_eq!(
        read(&product, ".github/workflows/zizmor.yml"),
        wrapper("zizmor", &changed, false)
    );
}

#[test]
fn a_target_outside_origin_main_is_refused() {
    let fleet = Fleet::new();
    let product = fleet.product("product", OLD_PIN);
    write(&fleet.workspace, "NOTES.md", "not pushed\n");
    let unpushed = commit(&fleet.workspace, "local only");
    let before = snapshot(&[&product]);

    let problems = fleet_repin(
        &fleet.workspace,
        std::slice::from_ref(&product),
        Some(&unpushed),
    )
    .expect_err("an unpushed target is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-target"
                && problem.message.contains(&unpushed)),
        "{problems:?}"
    );
    assert_eq!(snapshot(&[&product]), before, "nothing is written");
}

#[test]
fn a_target_with_a_stale_reusable_blob_is_refused() {
    let fleet = Fleet::new();
    change_zizmor(&fleet);
    let product = fleet.product("product", OLD_PIN);
    let before = snapshot(&[&product]);

    let problems = fleet_repin(
        &fleet.workspace,
        std::slice::from_ref(&product),
        Some(&fleet.pinned),
    )
    .expect_err("a target with an older reusable-zizmor.yml is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-blob"
                && problem.message.contains("reusable-zizmor.yml")
                && problem.message.contains(&fleet.pinned)),
        "{problems:?}"
    );
    assert_eq!(snapshot(&[&product]), before, "nothing is written");
}

#[test]
fn a_checkout_with_uncommitted_workflow_changes_is_refused() {
    let fleet = Fleet::new();
    let product = fleet.product("product", OLD_PIN);
    let edited = format!("{}# a local edit\n", ci(OLD_PIN));
    write(&product, ".github/workflows/ci.yml", &edited);
    let before = snapshot(&[&product]);

    let problems = fleet_repin(&fleet.workspace, std::slice::from_ref(&product), None)
        .expect_err("a checkout with uncommitted workflow changes is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-dirty"
                && problem.message.contains(&product.display().to_string())),
        "{problems:?}"
    );
    assert_eq!(
        snapshot(&[&product]),
        before,
        "the local edit is still there"
    );
}

#[test]
fn a_wrapper_that_differs_beyond_its_pin_is_refused() {
    let fleet = Fleet::new();
    let clean = fleet.product("clean", OLD_PIN);
    let drifted = fleet.product("drifted", OLD_PIN);
    let changed =
        wrapper("zizmor", OLD_PIN, false).replace("branches: [main]", "branches: [main, next]");
    write(&drifted, ".github/workflows/zizmor.yml", &changed);
    commit(&drifted, "drift the zizmor wrapper");
    let before = snapshot(&[&clean, &drifted]);

    let problems = fleet_repin(&fleet.workspace, &[clean.clone(), drifted.clone()], None)
        .expect_err("a wrapper that differs beyond its pin is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-wrapper"
                && problem.message.contains(&drifted.display().to_string())
                && problem.message.contains("zizmor.yml")),
        "{problems:?}"
    );
    assert_eq!(
        snapshot(&[&clean, &drifted]),
        before,
        "neither checkout is changed"
    );
}

#[test]
fn a_target_other_than_the_workspace_pin_is_refused_with_its_reason() {
    let fleet = Fleet::new();
    let product = fleet.product("product", OLD_PIN);
    let before = snapshot(&[&product]);

    let problems = fleet_repin(
        &fleet.workspace,
        std::slice::from_ref(&product),
        Some("HEAD"),
    )
    .expect_err("pinning another commit than the workspace's wrappers is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-wrapper"
                && problem.message.contains("re-pin the workspace first")),
        "{problems:?}"
    );
    assert_eq!(snapshot(&[&product]), before, "nothing is written");
}

#[test]
fn a_pinned_baseline_submodule_is_refused() {
    let fleet = Fleet::new();
    let baseline = fleet.workspace.join("repos/product");
    repin_support::init(&baseline);
    write(&baseline, ".github/workflows/ci.yml", &ci(OLD_PIN));
    commit(&baseline, "baseline");
    let before = snapshot(&[&baseline]);

    let problems = fleet_repin(&fleet.workspace, std::slice::from_ref(&baseline), None)
        .expect_err("a checkout under repos/ is refused");

    assert!(
        problems
            .iter()
            .any(|problem| problem.code == "fleet.repin-baseline"),
        "{problems:?}"
    );
    assert_eq!(snapshot(&[&baseline]), before, "nothing is written");
}
