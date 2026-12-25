//! The two checks of `reusable-release-artifact.yml`, run exactly as the workflow runs them.
//!
//! A reusable workflow cannot be called in a way that is expected to fail: a failed job fails the
//! caller's run. So the decision whether to publish lives in two Python blocks, each between two
//! marker comments in the workflow, and this test lifts them out and runs them against fixtures it
//! generates. Editing a block in the workflow is editing what this test runs; there is no copy.
//!
//! The binaries are synthetic ELF files: a 64-byte header with the machine field set, followed by
//! the `GLIBC_x.y` version strings a dynamic binary carries in `.dynstr`. That is all the check
//! reads, so a real compiler is not needed to exercise every refusal.

#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/checkout.rs"]
mod checkout;

use checkout::workspace_root;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

const WORKFLOW: &str = ".github/workflows/reusable-release-artifact.yml";
const ARTIFACT: &str = "artifact-check";
const SBOM: &str = "sbom-check";

const EM_AARCH64: u16 = 183;
const EM_X86_64: u16 = 62;

/// The Python block between the markers of `name`, with the YAML indentation removed.
fn block(name: &str) -> String {
    let (begin_marker, end_marker) = (format!("# BEGIN {name}"), format!("# END {name}"));
    let path = workspace_root().join(WORKFLOW);
    let source = fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("{} must exist: {error}", path.display()));
    let lines = source.lines().collect::<Vec<_>>();
    let begin = lines
        .iter()
        .position(|line| line.trim() == begin_marker)
        .unwrap_or_else(|| panic!("{WORKFLOW} has no `{begin_marker}` line"));
    let end = lines
        .iter()
        .position(|line| line.trim() == end_marker)
        .unwrap_or_else(|| panic!("{WORKFLOW} has no `{end_marker}` line"));
    assert!(
        begin < end,
        "`{begin_marker}` must come before `{end_marker}`"
    );
    let first = lines.get(begin).copied().unwrap_or_default();
    let indent = first.len() - first.trim_start().len();
    lines
        .get(begin..=end)
        .unwrap_or_default()
        .iter()
        .map(|line| line.get(indent..).unwrap_or("").trim_end())
        .collect::<Vec<_>>()
        .join("\n")
}

/// Runs a block of the workflow with two paths; returns (success, combined output).
fn run(name: &str, dir: &Path, arguments: [&Path; 2]) -> (bool, String) {
    let script = dir.join(format!("{name}.py"));
    fs::write(&script, block(name)).expect("write script");
    let output = Command::new("python3")
        .arg(&script)
        .args(arguments)
        .output()
        .expect("python3 runs");
    let text = format!(
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    (output.status.success(), text)
}

/// A minimal little-endian ELF64 file for `machine` that requires the given glibc versions.
fn elf(machine: u16, glibc: &[&str]) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(128);
    bytes.extend_from_slice(b"\x7fELF");
    bytes.extend_from_slice(&[2, 1, 1]); // ELFCLASS64, little endian, EV_CURRENT
    bytes.resize(16, 0);
    bytes.extend_from_slice(&3_u16.to_le_bytes()); // ET_DYN
    bytes.extend_from_slice(&machine.to_le_bytes());
    bytes.resize(64, 0);
    bytes.extend_from_slice(b"\0libc.so.6\0");
    for version in glibc {
        bytes.extend_from_slice(version.as_bytes());
        bytes.push(0);
    }
    bytes
}

struct Case {
    root: PathBuf,
}

impl Case {
    fn new(name: &str) -> Self {
        let root = std::env::temp_dir().join(format!(
            "ratatoskr-artifact-check-{}-{name}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("units")).expect("units dir");
        fs::create_dir_all(root.join("out")).expect("out dir");
        Self { root }
    }

    fn unit(&self, name: &str, exec_start: &str) -> &Self {
        let body = format!(
            "[Unit]\nDescription=fixture\n\n[Service]\nType=exec\n\
             ExecStartPre=/usr/local/bin/ignored-pre check-config\nExecStart={exec_start}\n\n\
             [Install]\nWantedBy=ratatoskr.target\n"
        );
        fs::write(self.root.join("units").join(name), body).expect("write unit");
        self
    }

    fn binary(&self, name: &str, bytes: &[u8]) -> &Self {
        fs::write(self.out().join(name), bytes).expect("write binary");
        self
    }

    fn out(&self) -> PathBuf {
        self.root.join("out")
    }

    fn run(&self) -> (bool, String) {
        run(
            ARTIFACT,
            &self.root,
            [&self.root.join("units"), &self.out()],
        )
    }
}

impl Drop for Case {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn good() -> Vec<u8> {
    elf(
        EM_AARCH64,
        &["GLIBC_2.17", "GLIBC_2.34", "GLIBC_2.36", "GLIBC_PRIVATE"],
    )
}

fn assert_refused(case: &Case, needle: &str) {
    let (success, output) = case.run();
    assert!(!success, "the check accepted a bad artifact:\n{output}");
    assert!(
        output.contains(needle),
        "the refusal does not name `{needle}`:\n{output}"
    );
    assert!(
        !case.out().join("SHA256SUMS").exists(),
        "a refused artifact must not get a SHA256SUMS file"
    );
}

#[test]
fn a_unit_binary_missing_from_the_export_is_refused() {
    let case = Case::new("missing");
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .unit("svc-b.service", "-/usr/local/bin/svc-b --flag")
        .binary("svc-a", &good());
    assert_refused(&case, "svc-b");
}

#[test]
fn a_binary_for_another_machine_is_refused() {
    let case = Case::new("x86");
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .binary("svc-a", &elf(EM_X86_64, &["GLIBC_2.17"]));
    assert_refused(&case, "aarch64");
}

#[test]
fn a_binary_that_needs_a_newer_glibc_is_refused() {
    let case = Case::new("glibc");
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .binary("svc-a", &elf(EM_AARCH64, &["GLIBC_2.17", "GLIBC_2.38"]));
    assert_refused(&case, "GLIBC_2.38");
}

#[test]
fn a_file_that_no_unit_starts_is_refused() {
    let case = Case::new("extra");
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .binary("svc-a", &good())
        .binary("stray", &good());
    assert_refused(&case, "stray");
}

/// A template unit (`*@.service`) starts a host program, such as `/usr/bin/ob` that npm installs,
/// and never a binary that the repository builds (`docs/specs/release-artifacts.md`). The check must not
/// ask the export stage for it.
#[test]
fn a_template_unit_is_not_read() {
    let case = Case::new("template");
    let a = good();
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .unit(
            "ratatoskr-notes-sync-pull@.service",
            "/usr/bin/ob sync --continuous --path /mnt/nvme/ratatoskr/notes/trees/%i",
        )
        .binary("svc-a", &a);
    let (success, output) = case.run();
    assert!(
        success,
        "the check read the template unit and refused the artifact:\n{output}"
    );
    let sums = fs::read_to_string(case.out().join("SHA256SUMS")).expect("SHA256SUMS written");
    assert_eq!(sums, format!("{}  svc-a\n", hex(&a)));
}

#[test]
fn a_complete_export_is_accepted_and_summed() {
    let case = Case::new("complete");
    let a = good();
    let b = elf(EM_AARCH64, &["GLIBC_2.17"]);
    case.unit("svc-a.service", "/usr/local/bin/svc-a")
        .unit("svc-b.service", "/usr/local/bin/svc-b serve")
        .binary("svc-a", &a)
        .binary("svc-b", &b);
    let (success, output) = case.run();
    assert!(success, "the check refused a good artifact:\n{output}");
    let sums = fs::read_to_string(case.out().join("SHA256SUMS")).expect("SHA256SUMS written");
    let expected = format!("{}  svc-a\n{}  svc-b\n", hex(&a), hex(&b));
    assert_eq!(
        sums, expected,
        "SHA256SUMS must be `sha256sum -c` format, sorted"
    );
}

/// A lock file with a crate of the workspace, one of a registry and one of a Git repository.
const LOCK: &str = r#"
version = 4

[[package]]
name = "svc-a"
version = "0.1.0"
dependencies = ["serde", "wire"]

[[package]]
name = "serde"
version = "1.0.229"
source = "registry+https://github.com/rust-lang/crates.io-index"

[[package]]
name = "wire"
version = "0.1.0"
source = "git+https://github.com/po4yka/ratatoskr-contracts?rev=0000000#0000000"
"#;

/// The answer of the SBOM check for `lock` and an SPDX document with these crates. The scanner gives
/// no package URL to a crate of the repository itself, because it is in no registry.
fn check_sbom(name: &str, lock: &str, crates: &[(&str, &str)]) -> (bool, String) {
    let case = Case::new(name);
    let mut packages = vec![serde_json::json!({"name": "/tmp/out", "SPDXID": "SPDXRef-Root"})];
    packages.extend(crates.iter().map(|(name, version)| {
        let mut references = vec![serde_json::json!({
            "referenceCategory": "SECURITY",
            "referenceType": "cpe23Type",
            "referenceLocator": format!("cpe:2.3:a:{name}:{name}:{version}:*:*:*:*:rust:*:*"),
        })];
        if *name != "svc-a" {
            references.push(serde_json::json!({
                "referenceCategory": "PACKAGE-MANAGER",
                "referenceType": "purl",
                "referenceLocator": format!("pkg:cargo/{name}@{version}"),
            }));
        }
        serde_json::json!({"name": name, "versionInfo": version, "externalRefs": references})
    }));
    let (lock_file, sbom) = (case.root.join("Cargo.lock"), case.root.join("sbom.json"));
    fs::write(&lock_file, lock).expect("write lock");
    let document = serde_json::json!({"spdxVersion": "SPDX-2.3", "packages": packages});
    fs::write(&sbom, document.to_string()).expect("write SBOM");
    run(SBOM, &case.root, [&lock_file, &sbom])
}

#[test]
fn an_sbom_that_names_every_crate_of_the_lock_file_is_accepted() {
    let (success, output) = check_sbom(
        "sbom-complete",
        LOCK,
        &[("svc-a", "0.1.0"), ("serde", "1.0.229"), ("wire", "0.1.0")],
    );
    assert!(success, "the check refused a complete SBOM:\n{output}");
}

/// What a scan of the binaries alone gives, because a Rust binary does not list its crates.
#[test]
fn an_sbom_without_a_crate_is_refused() {
    let (success, output) = check_sbom("sbom-empty", LOCK, &[]);
    assert!(!success, "the check accepted an empty SBOM:\n{output}");
    assert!(output.contains("serde 1.0.229"), "{output}");
}

#[test]
fn an_sbom_with_another_version_of_a_crate_is_refused() {
    let (success, output) = check_sbom(
        "sbom-version",
        LOCK,
        &[("svc-a", "0.1.0"), ("serde", "1.0.228"), ("wire", "0.1.0")],
    );
    assert!(!success, "the check accepted a wrong version:\n{output}");
    assert!(output.contains("serde 1.0.229"), "{output}");
}

#[test]
fn a_lock_file_without_a_crate_is_refused() {
    let (success, output) = check_sbom("sbom-lock", "version = 4\n", &[]);
    assert!(!success, "the check accepted an empty lock file:\n{output}");
}

fn hex(bytes: &[u8]) -> String {
    use std::fmt::Write as _;
    Sha256::digest(bytes)
        .iter()
        .fold(String::new(), |mut out, byte| {
            let _ = write!(out, "{byte:02x}");
            out
        })
}
