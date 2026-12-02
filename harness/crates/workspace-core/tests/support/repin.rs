//! A throwaway workspace whose wrappers pin the commit holding its reusable workflows, and
//! product checkouts that call it. Shared by the `ws fleet repin` core and command tests.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};

static NEXT_FIXTURE: AtomicU64 = AtomicU64::new(1);

pub(crate) const PREFIX: &str = "po4yka/ratatoskr-workspace/.github/workflows/";
pub(crate) const REUSABLE: [&str; 6] = [
    "fleet",
    "zizmor",
    "openspec",
    "advisories",
    "dependabot-automerge",
    "release-artifact",
];
/// The wrappers every repository carries, and the reusable workflow each one calls.
pub(crate) const WRAPPERS: [(&str, &str); 5] = [
    ("fleet.yml", "fleet"),
    ("zizmor.yml", "zizmor"),
    ("openspec.yml", "openspec"),
    ("dependabot-automerge.yml", "dependabot-automerge"),
    ("advisories.yml", "advisories"),
];
pub(crate) const OLD_PIN: &str = "1111111111111111111111111111111111111111";
pub(crate) const SITE_BUNDLE: &str = "po4yka/ratatoskr-site-sdk/.github/workflows/reusable-site-bundle.yml@2222222222222222222222222222222222222222";

/// A workspace whose wrappers pin the commit that added the reusable workflows, plus product
/// checkouts created on demand.
pub(crate) struct Fleet {
    root: PathBuf,
    pub(crate) workspace: PathBuf,
    /// The commit that holds the reusable workflows and that the workspace's wrappers pin.
    pub(crate) pinned: String,
}

impl Fleet {
    pub(crate) fn new() -> Self {
        let sequence = NEXT_FIXTURE.fetch_add(1, Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "ratatoskr-repin-fixture-{}-{sequence}",
            std::process::id()
        ));
        fs::create_dir_all(&root).expect("create fixture root");
        let workspace = root.join("workspace");
        init(&workspace);
        for name in REUSABLE {
            write(
                &workspace,
                &format!(".github/workflows/reusable-{name}.yml"),
                &format!("name: reusable {name}\non: workflow_call\n"),
            );
        }
        let pinned = commit(&workspace, "reusable workflows");
        for (file, reusable) in WRAPPERS {
            write(
                &workspace,
                &format!(".github/workflows/{file}"),
                &wrapper(reusable, &pinned, file == "advisories.yml"),
            );
        }
        commit(&workspace, "wrappers");
        publish(&workspace);
        Self {
            root,
            workspace,
            pinned,
        }
    }

    /// A clean product checkout whose wrappers and `ci.yml` call the workspace at `pin`.
    pub(crate) fn product(&self, name: &str, pin: &str) -> PathBuf {
        let checkout = self.root.join(name);
        init(&checkout);
        for (file, reusable) in WRAPPERS {
            write(
                &checkout,
                &format!(".github/workflows/{file}"),
                &wrapper(reusable, pin, false),
            );
        }
        write(&checkout, ".github/workflows/ci.yml", &ci(pin));
        commit(&checkout, "product");
        checkout
    }
}

impl Drop for Fleet {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

pub(crate) fn wrapper(reusable: &str, pin: &str, workspace_form: bool) -> String {
    let with = if workspace_form {
        "    with:\n      manifest-dir: harness\n"
    } else {
        ""
    };
    format!(
        "# The shared {reusable} check.\nname: {reusable}\non:\n  push:\n    branches: [main]\njobs:\n  \
         {reusable}:\n    uses: {PREFIX}reusable-{reusable}.yml@{pin} # main\n{with}"
    )
}

pub(crate) fn ci(pin: &str) -> String {
    format!(
        "name: ci\non: push\njobs:\n  gate:\n    runs-on: ubuntu-latest\n    steps:\n      - run: \
         true\n  release:\n    uses: {PREFIX}reusable-release-artifact.yml@{pin} # main\n  bundle:\n    \
         uses: {SITE_BUNDLE}\n"
    )
}

pub(crate) fn init(repository: &Path) {
    fs::create_dir_all(repository).expect("create fixture repository");
    git(repository, &["init", "--quiet", "--initial-branch", "main"]);
    git(
        repository,
        &["config", "user.email", "fixture@example.invalid"],
    );
    git(repository, &["config", "user.name", "Fixture"]);
    git(repository, &["config", "commit.gpgsign", "false"]);
}

pub(crate) fn write(root: &Path, path: &str, text: &str) {
    let file = root.join(path);
    fs::create_dir_all(file.parent().expect("fixture parent")).expect("create fixture parent");
    fs::write(file, text).expect("write fixture file");
}

pub(crate) fn read(root: &Path, path: &str) -> String {
    fs::read_to_string(root.join(path)).expect("read fixture file")
}

/// Commits everything and returns the new commit's SHA.
pub(crate) fn commit(repository: &Path, message: &str) -> String {
    git(repository, &["add", "--all"]);
    git(repository, &["commit", "--quiet", "-m", message]);
    git(repository, &["rev-parse", "HEAD"])
}

/// Makes `origin/main` point at `HEAD`, as after a push.
pub(crate) fn publish(repository: &Path) {
    git(
        repository,
        &["update-ref", "refs/remotes/origin/main", "HEAD"],
    );
}

pub(crate) fn git(repository: &Path, arguments: &[&str]) -> String {
    let output = Command::new("git")
        .args(arguments)
        .current_dir(repository)
        .env("GIT_AUTHOR_DATE", "2000-01-01T00:00:00Z")
        .env("GIT_COMMITTER_DATE", "2000-01-01T00:00:00Z")
        .output()
        .expect("run Git fixture command");
    assert!(
        output.status.success(),
        "git {arguments:?} failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout)
        .expect("Git output is UTF-8")
        .trim()
        .to_owned()
}
