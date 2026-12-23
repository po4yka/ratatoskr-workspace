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
        "a58288500ad1cfb88f06d4ebc3f15c766f74973b",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "367beed4cf37dc9c5d32333141852dd7a694342d",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "bb8d731342d660477a3524865302223099947424",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "2ec857fda111d1f97393b5ff46c63de3da881a7d",
    ),
    (
        "contracts",
        "repos/contracts",
        "029883052bd9ea7eb3335a2af983dca9ed67a403",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "ad571c6c2629a487b7b8af96a3632a069e2322ee",
    ),
    (
        "extractor",
        "repos/extractor",
        "f563ca4e9c1deb97abcf32e43bbc49ea54fec720",
    ),
    (
        "github",
        "repos/github",
        "2158dc90eb1018b121b4e752d98952b0a7f6c3af",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "a1026b94f74c4fe2eec77c8d4e4a28823853109c",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "254b5cd927ed362d7ba7b180e54b3274e7c55fb4",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "b2804426c4ea921915a94d3f80b27a11f230923b",
    ),
    (
        "notes",
        "repos/notes",
        "b4d91efc4f945a5f83a18b2da97917fc617d66c0",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "4e623c6b0d08554e2df34b57c13e958b70d195a0",
    ),
    (
        "platform",
        "repos/platform",
        "20a0c66408d4d0da9d94af4b6e252d58c7eb1a10",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "09bba65202ffb7628f3fe845faf9e92a769d21af",
    ),
    (
        "sites",
        "repos/sites",
        "1738ac6d36fbc121d9e5f2ab033d681eba5de663",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "4f21c04d87c4f486b3c91e5e1d61d1f24f18b0e9",
    ),
    (
        "threads",
        "repos/social/threads",
        "a2cf23c7d4e152f05056d34100d97550f16cbe12",
    ),
    (
        "vault",
        "repos/vault",
        "942298f38e1fe9d95308901f0948b6fd465fad0f",
    ),
    (
        "web",
        "repos/clients/web",
        "b92e1a163ba64aedfcbc6af8eaf2f2e009460885",
    ),
    (
        "x",
        "repos/social/x",
        "b83d56a6d8af2b56bf7e36082c7b36502569f1af",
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
