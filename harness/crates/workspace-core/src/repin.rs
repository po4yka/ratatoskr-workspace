//! `ws fleet repin`: raise every reference to a workspace reusable workflow in a set of checkouts to
//! one target commit.
//!
//! A reference is `po4yka/ratatoskr-workspace/.github/workflows/reusable-<name>.yml@<sha>` with a
//! 40-hex SHA. Only those 40 bytes change. The default target is the one commit that the
//! workspace's own committed wrappers pin: the workspace cannot pin the commit that holds its
//! wrappers, so that is the commit every other repository must pin for the wrappers to stay
//! byte-identical across the fleet.

use crate::{ManifestDiagnostic, git_output, git_status};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

const PREFIX: &str = "po4yka/ratatoskr-workspace/.github/workflows/reusable-";
const SUFFIX: &str = ".yml@";
const SHA_LENGTH: usize = 40;
const WORKFLOWS: &str = ".github/workflows";
/// The wrappers whose pin defines the default target.
const WRAPPERS: [&str; 5] = [
    ".github/workflows/fleet.yml",
    ".github/workflows/zizmor.yml",
    ".github/workflows/openspec.yml",
    ".github/workflows/advisories.yml",
    ".github/workflows/dependabot-automerge.yml",
];

/// One reference that a re-pin changes.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RepinChange {
    /// The workflow file that holds the reference, relative to the checkout.
    pub file: String,
    /// The workspace reusable workflow the reference calls, as a workspace path.
    pub workflow: String,
    /// The SHA the reference pinned before.
    pub old: String,
    /// The SHA the reference pins after.
    pub new: String,
}

/// What a re-pin does to one checkout. No changes means the checkout is current.
#[derive(Debug, Eq, PartialEq)]
pub struct CheckoutRepin {
    /// The checkout as the caller named it.
    pub checkout: PathBuf,
    /// The references that changed, in file and position order.
    pub changes: Vec<RepinChange>,
}

/// What one `fleet_repin` run did.
#[derive(Debug, Eq, PartialEq)]
pub struct RepinReport {
    /// The 40-hex commit every reference now pins.
    pub target: String,
    /// One entry per given checkout, in the given order.
    pub checkouts: Vec<CheckoutRepin>,
}

/// The wrappers that must be byte-identical to the workspace's copies. `advisories.yml` is not
/// one: the workspace's own copy passes `manifest-dir: harness`.
const SHARED_WRAPPERS: [&str; 4] = [
    ".github/workflows/fleet.yml",
    ".github/workflows/zizmor.yml",
    ".github/workflows/openspec.yml",
    ".github/workflows/dependabot-automerge.yml",
];

/// One workspace reusable-workflow reference found in a file.
struct Reference {
    workflow: String,
    sha: String,
    /// Byte offset of the SHA in the file.
    start: usize,
}

/// The new content of one file and the references that changed in it.
struct FilePlan {
    path: PathBuf,
    content: String,
}

/// Raises every reference to a workspace reusable workflow in `checkouts` to one target commit.
///
/// # Errors
///
/// Returns diagnostics and writes nothing when the target cannot be resolved or is not on
/// `origin/main`, when a called reusable workflow differs at the target, when a checkout has
/// uncommitted workflow changes, or when a shared wrapper would still differ from the workspace.
pub fn fleet_repin(
    workspace: &Path,
    checkouts: &[PathBuf],
    to: Option<&str>,
) -> Result<RepinReport, Vec<ManifestDiagnostic>> {
    let target = resolve_target(workspace, to)?;
    check_published(workspace, &target)?;
    let mut blobs = BlobCheck::new(workspace, &target);
    let mut plans = Vec::new();
    let mut reports = Vec::new();
    let mut problems = Vec::new();
    for checkout in checkouts {
        match plan_checkout(checkout, &target, &mut blobs) {
            Ok((files, changes)) => {
                plans.extend(files);
                reports.push(CheckoutRepin {
                    checkout: checkout.clone(),
                    changes,
                });
            }
            Err(mut found) => problems.append(&mut found),
        }
    }
    if !problems.is_empty() {
        return Err(problems);
    }
    let mut written = Vec::new();
    for plan in &plans {
        if let Err(error) = write_atomically(&plan.path, &plan.content) {
            let mut problem = io_diagnostic(&plan.path, &error);
            if !written.is_empty() {
                problem.message = format!(
                    "{}; these files were already rewritten and are left so: {}",
                    problem.message,
                    written.join(", ")
                );
            }
            return Err(vec![problem]);
        }
        written.push(format!("`{}`", plan.path.display()));
    }
    Ok(RepinReport {
        target,
        checkouts: reports,
    })
}

/// Every workspace reusable-workflow reference in `text`, in order.
fn references(text: &str) -> Vec<Reference> {
    let mut found = Vec::new();
    let mut from = 0;
    while let Some(offset) = text.get(from..).and_then(|rest| rest.find(PREFIX)) {
        let name_start = from + offset + PREFIX.len();
        from = name_start;
        if let Some(reference) = reference_at(text, name_start) {
            found.push(reference);
        }
    }
    found
}

/// The reference whose workflow name starts at `name_start`, when the bytes there form one.
fn reference_at(text: &str, name_start: usize) -> Option<Reference> {
    let rest = text.get(name_start..)?;
    let name_length = rest
        .bytes()
        .take_while(|byte| byte.is_ascii_lowercase() || *byte == b'-')
        .count();
    let name = rest.get(..name_length).filter(|name| !name.is_empty())?;
    let after_name = rest.get(name_length..)?;
    if !after_name.starts_with(SUFFIX) {
        return None;
    }
    let start = name_start + name_length + SUFFIX.len();
    let sha = text.get(start..start + SHA_LENGTH)?;
    let is_hex = sha
        .bytes()
        .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte));
    let longer = text
        .as_bytes()
        .get(start + SHA_LENGTH)
        .is_some_and(u8::is_ascii_alphanumeric);
    (is_hex && !longer).then(|| Reference {
        workflow: format!("{WORKFLOWS}/reusable-{name}.yml"),
        sha: sha.to_owned(),
        start,
    })
}

/// The commit `--to` names, or else the one commit the workspace's committed wrappers pin.
fn resolve_target(workspace: &Path, to: Option<&str>) -> Result<String, Vec<ManifestDiagnostic>> {
    if let Some(revision) = to {
        let spec = format!("{revision}^{{commit}}");
        return git_output(workspace, &["rev-parse", "--verify", "--quiet", &spec])
            .map(|sha| sha.trim().to_owned())
            .filter(|sha| sha.len() == SHA_LENGTH)
            .ok_or_else(|| {
                vec![diagnostic(
                    "fleet.repin-target",
                    format!("`{revision}` is not a commit of the workspace"),
                )]
            });
    }
    let mut pins = BTreeSet::new();
    for wrapper in WRAPPERS {
        let text =
            git_output(workspace, &["show", &format!("HEAD:{wrapper}")]).ok_or_else(|| {
                vec![diagnostic(
                    "fleet.repin-target",
                    format!("the workspace `HEAD` has no `{wrapper}` to take the target pin from"),
                )]
            })?;
        pins.extend(references(&text).into_iter().map(|reference| reference.sha));
    }
    let mut pins = pins.into_iter();
    match (pins.next(), pins.next()) {
        (Some(pin), None) => Ok(pin),
        _ => Err(vec![diagnostic(
            "fleet.repin-target",
            "the workspace's wrappers do not pin one single commit; name the target with `--to`"
                .to_owned(),
        )]),
    }
}

/// Refuses a target that `origin/main` of the workspace does not contain: a pin must name a commit
/// that GitHub has.
fn check_published(workspace: &Path, target: &str) -> Result<(), Vec<ManifestDiagnostic>> {
    let remote = "refs/remotes/origin/main";
    if git_output(workspace, &["rev-parse", "--verify", "--quiet", remote]).is_none() {
        return Err(vec![diagnostic(
            "fleet.repin-target",
            "the workspace has no `origin/main`; fetch it before re-pinning".to_owned(),
        )]);
    }
    if git_status(workspace, &["merge-base", "--is-ancestor", target, remote]) {
        Ok(())
    } else {
        Err(vec![diagnostic(
            "fleet.repin-target",
            format!("the target {target} is not on the workspace's `origin/main`; push it first"),
        )])
    }
}

/// Compares, once per reusable workflow, its blob at the target with its blob at the workspace
/// `HEAD`. The drift check compares the same two blobs against `main`.
struct BlobCheck<'a> {
    workspace: &'a Path,
    target: &'a str,
    checked: BTreeMap<String, bool>,
}

impl<'a> BlobCheck<'a> {
    fn new(workspace: &'a Path, target: &'a str) -> Self {
        Self {
            workspace,
            target,
            checked: BTreeMap::new(),
        }
    }

    fn holds_head_blob(&mut self, workflow: &str) -> bool {
        if let Some(same) = self.checked.get(workflow) {
            return *same;
        }
        let blob = |revision: &str| {
            git_output(
                self.workspace,
                &[
                    "rev-parse",
                    "--verify",
                    "--quiet",
                    &format!("{revision}:{workflow}"),
                ],
            )
        };
        let same = matches!((blob(self.target), blob("HEAD")), (Some(at_target), Some(at_head)) if at_target == at_head);
        self.checked.insert(workflow.to_owned(), same);
        same
    }
}

/// The files to rewrite in one checkout and the references that change.
fn plan_checkout(
    checkout: &Path,
    target: &str,
    blobs: &mut BlobCheck<'_>,
) -> Result<(Vec<FilePlan>, Vec<RepinChange>), Vec<ManifestDiagnostic>> {
    check_not_baseline(checkout, blobs.workspace)?;
    check_clean(checkout)?;
    let is_workspace = same_repository(checkout, blobs.workspace);
    let mut files = Vec::new();
    let mut changes = Vec::new();
    let mut problems = Vec::new();
    for name in workflow_files(checkout)? {
        let relative = format!("{WORKFLOWS}/{name}");
        let path = checkout.join(&relative);
        let text = fs::read_to_string(&path).map_err(|error| vec![io_diagnostic(&path, &error)])?;
        let mut content = text.clone();
        for reference in references(&text) {
            if !blobs.holds_head_blob(&reference.workflow) {
                problems.push(diagnostic(
                    "fleet.repin-blob",
                    format!(
                        "`{}` calls `{}`, which at the target {target} is absent or differs from \
                         the workspace `HEAD`",
                        checkout.join(&relative).display(),
                        reference.workflow
                    ),
                ));
                continue;
            }
            if reference.sha == target {
                continue;
            }
            content.replace_range(reference.start..reference.start + SHA_LENGTH, target);
            changes.push(RepinChange {
                file: relative.clone(),
                workflow: reference.workflow,
                old: reference.sha,
                new: target.to_owned(),
            });
        }
        if !is_workspace && SHARED_WRAPPERS.contains(&relative.as_str()) {
            problems.extend(wrapper_drift(
                blobs.workspace,
                checkout,
                &relative,
                &content,
            ));
        }
        if content != text {
            files.push(FilePlan { path, content });
        }
    }
    if problems.is_empty() {
        Ok((files, changes))
    } else {
        Err(problems)
    }
}

/// Refuses a checkout that is not a Git checkout or has uncommitted changes under its workflow
/// directory: a re-pin must never mix with, or overwrite, local edits.
fn check_clean(checkout: &Path) -> Result<(), Vec<ManifestDiagnostic>> {
    let arguments = [
        "status",
        "--porcelain",
        "--untracked-files=all",
        "--",
        WORKFLOWS,
    ];
    match git_output(checkout, &arguments) {
        Some(status) if status.trim().is_empty() => Ok(()),
        Some(_) => Err(vec![diagnostic(
            "fleet.repin-dirty",
            format!(
                "`{}` has uncommitted changes under `{WORKFLOWS}`; commit or discard them first",
                checkout.display()
            ),
        )]),
        None => Err(vec![diagnostic(
            "fleet.repin-checkout",
            format!("`{}` is not a Git checkout", checkout.display()),
        )]),
    }
}

/// Refuses a checkout under the workspace's `repos/`: those are the pinned baselines, which no
/// command may edit (AGENTS.md, invariant 1). A re-pin runs in a task worktree.
fn check_not_baseline(checkout: &Path, workspace: &Path) -> Result<(), Vec<ManifestDiagnostic>> {
    let baselines = fs::canonicalize(workspace).map(|root| root.join("repos"));
    let inside = match (fs::canonicalize(checkout), baselines) {
        (Ok(checkout), Ok(baselines)) => checkout.starts_with(baselines),
        _ => false,
    };
    if inside {
        Err(vec![diagnostic(
            "fleet.repin-baseline",
            format!(
                "`{}` is a pinned baseline under `repos/`; re-pin a task worktree of it instead",
                checkout.display()
            ),
        )])
    } else {
        Ok(())
    }
}

/// Whether `checkout` is the workspace itself, whose wrappers are the reference copies.
fn same_repository(checkout: &Path, workspace: &Path) -> bool {
    let top = git_output(checkout, &["rev-parse", "--show-toplevel"])
        .and_then(|top| fs::canonicalize(top.trim()).ok());
    top.is_some() && top == fs::canonicalize(workspace).ok()
}

/// A problem when a shared wrapper, after the re-pin, still differs from the workspace's committed
/// copy. Such a wrapper drifted in more than its pin, and a re-pin must not hide that.
fn wrapper_drift(
    workspace: &Path,
    checkout: &Path,
    relative: &str,
    content: &str,
) -> Option<ManifestDiagnostic> {
    let expected = git_output(workspace, &["show", &format!("HEAD:{relative}")])?;
    if expected == content {
        return None;
    }
    let message = if pin_all(&expected, content) {
        format!(
            "`{}`: `{relative}` would pin another commit than the workspace's own wrappers; \
             re-pin the workspace first, or run without `--to`",
            checkout.display()
        )
    } else {
        format!(
            "`{}`: `{relative}` differs from the workspace copy in more than its pin; bring it \
             back with `ws fleet init --force` first",
            checkout.display()
        )
    };
    Some(diagnostic("fleet.repin-wrapper", message))
}

/// Whether `expected`, with each of its references re-pinned to the pins `content` carries, is
/// `content`: the two files then differ in their pins only.
fn pin_all(expected: &str, content: &str) -> bool {
    let Some(pin) = references(content)
        .into_iter()
        .next()
        .map(|reference| reference.sha)
    else {
        return false;
    };
    let mut repinned = expected.to_owned();
    for reference in references(expected) {
        repinned.replace_range(reference.start..reference.start + SHA_LENGTH, &pin);
    }
    repinned == content
}

/// The `.yml` and `.yaml` files directly under the checkout's workflow directory, sorted.
fn workflow_files(checkout: &Path) -> Result<Vec<String>, Vec<ManifestDiagnostic>> {
    let directory = checkout.join(WORKFLOWS);
    let entries =
        fs::read_dir(&directory).map_err(|error| vec![io_diagnostic(&directory, &error)])?;
    let mut names = Vec::new();
    for entry in entries {
        let entry = entry.map_err(|error| vec![io_diagnostic(&directory, &error)])?;
        let is_file = entry.file_type().is_ok_and(|kind| kind.is_file());
        let name = entry.file_name().to_string_lossy().into_owned();
        let is_workflow = Path::new(&name)
            .extension()
            .is_some_and(|extension| extension == "yml" || extension == "yaml");
        if is_file && is_workflow {
            names.push(name);
        }
    }
    names.sort();
    Ok(names)
}

/// Writes `content` to a temporary file beside `path` and renames it over `path`, keeping the
/// file's permissions, so an interrupted run leaves either the old or the new file.
fn write_atomically(path: &Path, content: &str) -> io::Result<()> {
    let name = path
        .file_name()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no file name"))?;
    let temporary = path.with_file_name(format!(".{}.repin", name.to_string_lossy()));
    let permissions = fs::metadata(path)?.permissions();
    let result = fs::write(&temporary, content)
        .and_then(|()| fs::set_permissions(&temporary, permissions))
        .and_then(|()| fs::rename(&temporary, path));
    if result.is_err() {
        // Best effort: a leftover temporary file would make the next run refuse the checkout as
        // dirty without saying why.
        let _ = fs::remove_file(&temporary);
    }
    result
}

fn diagnostic(code: &'static str, message: String) -> ManifestDiagnostic {
    ManifestDiagnostic { code, message }
}

fn io_diagnostic(path: &Path, error: &io::Error) -> ManifestDiagnostic {
    diagnostic(
        "fleet.io",
        format!("`{}` could not be read or written: {error}", path.display()),
    )
}
