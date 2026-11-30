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
        "c7219128d0e3237f0230603969e8c35c7d1e1f8c",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "e58f17a6c767a24a608ffbd91cd698f4a0e19f25",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "958df56fd8fdcc49e68064db52fe0e11174e736b",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "fc759137a7b6fc790d9e6266a94b82d444c91bba",
    ),
    (
        "contracts",
        "repos/contracts",
        "eb0b477d0cf79688b0485936a6ece8c6cd32b267",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "6fc7822153c1efb48fbbead617d5aa0a8b27942c",
    ),
    (
        "extractor",
        "repos/extractor",
        "44a2d0fa76d5dcf2bfa4115a7537eae5076aaded",
    ),
    (
        "github",
        "repos/github",
        "4a87c74484ee9feb64423cdcbccbb06ba1c766ee",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "1987a407a1ce7f7eb4709ed3ca5a655743a5c6fa",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "cda172b3f658215728b1f6c8dbbcad0c2e72a67e",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "9439fd57f0b7f5c74fd490b132ff38df9f638e68",
    ),
    (
        "notes",
        "repos/notes",
        "0b74ca0c7ffaff512b6b6e43c34b42eb942adcab",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "44bfd9e037b23c0c8d907d626005ef9ae591f576",
    ),
    (
        "platform",
        "repos/platform",
        "83dcba6498ebaf2a3b7a97739d64b47ca47c25a8",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "ff99c61e0bf3b077a265376362daa2d85b7e7f39",
    ),
    (
        "sites",
        "repos/sites",
        "04119b421d5dc4838733216d7bc81e5604adc360",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "4c5074b78130de8f19d75fe05732204b72af767d",
    ),
    (
        "threads",
        "repos/social/threads",
        "3b11fd1464b9afe721d350868a3f6fa2639aaec8",
    ),
    (
        "vault",
        "repos/vault",
        "1f2f5679055f04f612510fcb20aeb6e8cfca6e18",
    ),
    (
        "web",
        "repos/clients/web",
        "0aeb776e01e46f45c29ec449c4651b914d1af5fc",
    ),
    (
        "x",
        "repos/social/x",
        "81929848e0c3e75fe19219c6d261f2cbeaaa4336",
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
        assert!(!repository.digest_inputs.is_empty());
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
    assert!(inspect_baseline(&root, &topology).diagnostics.is_empty());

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
