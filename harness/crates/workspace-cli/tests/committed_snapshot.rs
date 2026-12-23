//! Real committed WS-013 snapshot acceptance test.

#![allow(clippy::expect_used, clippy::panic)]

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use workspace_core::{
    compare_workspace_lock, generate_workspace_lock, inspect_baseline, inspect_git_topology,
    validate_manifest,
};

const EXPECTED_PINS: [(&str, &str, &str); 21] = [
    (
        "browser-extension",
        "repos/clients/browser-extension",
        "208cdcb1727399367f3eadd2646c4fed16a61479",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "cdf91f2497fd8c8ea0eba6883c7eb34bde222e7f",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "e67dd1e3c65d21a2564dd7d45bd0f6e9abac5d4c",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "42ffa40c0bf0f6cea1f862807abf513b05c05101",
    ),
    (
        "contracts",
        "repos/contracts",
        "d97d2c4e19b7e06bdeaa68d93a62c4e41b0b84e4",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "a94d9c25b73888c50c85c33a3882de7b27771439",
    ),
    (
        "extractor",
        "repos/extractor",
        "a4e0ddf862fac01139debba5d00ca302928fdf87",
    ),
    (
        "github",
        "repos/github",
        "c083f578b8c3b42525f750088d4667404af74b72",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "beb3da07be603961907c8995e9d6b8da74da2557",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "2ca39d87eddb2f294826b48504b67f5b01550bd6",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "587ff86f7c663cc12e66110e6879fdcd9c6cba0e",
    ),
    (
        "notes",
        "repos/notes",
        "ebe7b0bbf06baad7accac41ae60200ea7da44d89",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "052b88441aca019bd3cbb6ee796006bf528c0d9c",
    ),
    (
        "platform",
        "repos/platform",
        "1d07709300c600662abcc520e2f81d3f2a8ed7f6",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "a54a83ebbc707b57860cf2b077550e507ad188dc",
    ),
    (
        "sites",
        "repos/sites",
        "ed90ac4e514dc11f418fdbba9c1a3a5ba80f9403",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "b5bd8f984612c43f9d0930fb985d89bcb702a19b",
    ),
    (
        "threads",
        "repos/social/threads",
        "0e3b7cba5015a74cb30f497bc874be4899ce7a8e",
    ),
    (
        "vault",
        "repos/vault",
        "d75b28f68d9b99f4c263ed078fb97ef011eb6bb2",
    ),
    (
        "web",
        "repos/clients/web",
        "c6533d0c11d687f854d8d410d37ec64b6edcbc0d",
    ),
    (
        "x",
        "repos/social/x",
        "30311dd0ee1c521817b2d4be855b82b5ea39b32b",
    ),
];

#[test]
fn committed_workspace_is_complete_and_current() {
    let root = workspace_root();
    let manifest_source =
        fs::read_to_string(root.join("workspace.toml")).expect("committed workspace.toml exists");
    let manifest = validate_manifest(&manifest_source).expect("committed manifest is valid");
    let expected = EXPECTED_PINS
        .iter()
        .map(|(identity, path, commit)| (*identity, (*path, *commit)))
        .collect::<BTreeMap<_, _>>();

    assert_eq!(manifest.repositories().len(), expected.len());
    for repository in manifest.repositories() {
        let (path, _) = expected
            .get(repository.id.as_str())
            .expect("repository identity is audited");
        assert_eq!(&repository.path, path);
        assert_ne!(repository.digest_inputs, [] as [std::string::String; 0]);
    }

    let topology = inspect_git_topology(&root, &manifest);
    assert!(
        topology.diagnostics.is_empty(),
        "committed topology is invalid: {:?}",
        topology.diagnostics
    );
    for pin in &topology.pins {
        let (_, commit) = expected.get(pin.id.as_str()).expect("pin is audited");
        assert_eq!(&pin.commit, commit);
    }
    assert_eq!(
        inspect_baseline(&root, &topology).diagnostics,
        [] as [workspace_core::ManifestDiagnostic; 0]
    );

    let generated = generate_workspace_lock(&root, &manifest_source, &manifest, &topology)
        .expect("derive committed lock");
    assert!(
        generated
            .repositories
            .iter()
            .all(|repository| !repository.digests.is_empty())
    );
    let committed_lock =
        fs::read_to_string(root.join("workspace.lock")).expect("committed workspace.lock exists");
    assert!(
        compare_workspace_lock(&generated, &committed_lock).is_empty(),
        "committed lock is stale"
    );
}

fn workspace_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(3)
        .expect("workspace root ancestor")
        .to_owned()
}
