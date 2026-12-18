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
        "7a351ead9ad4c33ba69c56a58943bbcbe2f49964",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "e571eccf2fda80e33f19411dc398e86d862c7359",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "0927ad446095fa5de48b8e1fcb551417d8c419f5",
    ),
    (
        "contracts",
        "repos/contracts",
        "77909f714f08fa1c259e1c2a8dd0fa09547e26b4",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "c955a97eef3e87297a98e5d64cea4936ede24f44",
    ),
    (
        "extractor",
        "repos/extractor",
        "b754c6d906d1ebf4c5803823e5137e90ea00d805",
    ),
    (
        "github",
        "repos/github",
        "258b5602cc59e72d1fdd0615d70c49e26d22e029",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "5e21f67d201c568e065d0f2aa3e8b6e1b813272a",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "d023419c56073a1c4bb6da90fcacd29a39632033",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "7c72ae90afbc116994cd90988538f0e572b1efdf",
    ),
    (
        "notes",
        "repos/notes",
        "d16479ea01cd908fa1e5fc0e85f0a055fff87b5c",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "a91c346cb4fcc23eef59002935ca8c44dc1813b4",
    ),
    (
        "platform",
        "repos/platform",
        "3ab4efab355c419a60fa4a9f7b3ff651c3c88325",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "f7f3749840963a25e29a5f0a81c609f0861ed15b",
    ),
    (
        "sites",
        "repos/sites",
        "a452a091e106bd645c4172ff6c68175cc7915e2b",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "cd5e1e5b7538f96ec9e6772de090f2aed1c4188d",
    ),
    (
        "threads",
        "repos/social/threads",
        "363197c3507276d9fb5149790b5a5f4c248cdac0",
    ),
    (
        "vault",
        "repos/vault",
        "f6cef9677fc5a497cbedf494c41aa3e1c9d3802f",
    ),
    (
        "web",
        "repos/clients/web",
        "34afd6d8e8e7ed26173539a073350e577eabc503",
    ),
    (
        "x",
        "repos/social/x",
        "e2bf4d3c2abe10b2ba5f2b597bc3f3b763ae2b1f",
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
