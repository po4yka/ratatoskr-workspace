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
        "f846fc9a16cd545dc3d9643fa26db22bf1623cce",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "bab446a6b4ebc1587d836cc0e5a3e7e3b9b37779",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "fb852638e433c8267dd831ad7309eeaf9d8b91c9",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "cd8f020bbf20ec10ccee64e736e0e011f144f8f0",
    ),
    (
        "contracts",
        "repos/contracts",
        "a742aed1a60762d87cd07be516c56dd34564e0d2",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "c955a97eef3e87297a98e5d64cea4936ede24f44",
    ),
    (
        "extractor",
        "repos/extractor",
        "245d39e0eafac340cfeaa9061dd2960464cc83a9",
    ),
    (
        "github",
        "repos/github",
        "97ad42ac53a539ac71c2ef105710b29a153804a9",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "db39ee95a4bf505391b135dfd94c136d146df0f1",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "fb51cea51d44c1ca6a7afa945b859b229f82aa6b",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "7c72ae90afbc116994cd90988538f0e572b1efdf",
    ),
    (
        "notes",
        "repos/notes",
        "c14e4761caa06fa2e39026590be19973a657b985",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "a91c346cb4fcc23eef59002935ca8c44dc1813b4",
    ),
    (
        "platform",
        "repos/platform",
        "f4a24c207ec7ffa5b7fdf9f4169f43b414310e3a",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "f7f3749840963a25e29a5f0a81c609f0861ed15b",
    ),
    (
        "sites",
        "repos/sites",
        "5780939925556949ad806762218e8b2535dad810",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "32a0d1da3fa6e04838004ad09ee898e37493f6b1",
    ),
    (
        "threads",
        "repos/social/threads",
        "b79e18682c23480911d772c38b085e12028fb9e7",
    ),
    (
        "vault",
        "repos/vault",
        "457d1314055ab4a4aace8f6467153692e4231417",
    ),
    (
        "web",
        "repos/clients/web",
        "34afd6d8e8e7ed26173539a073350e577eabc503",
    ),
    (
        "x",
        "repos/social/x",
        "f25b86e113d275c10989bc75b1ed49317beac3dd",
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
