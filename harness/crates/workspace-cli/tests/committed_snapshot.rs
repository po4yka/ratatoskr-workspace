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
        "b24567c43853969e4576a0d5869fd4ac6059abbe",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "d0d0e3101e6ed49649f0c4fc740f9b7169206a20",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "2be8abe2653d0556fb506921466212514d569c1b",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "6a87ab7123d2ceefb9bd39d067c582f542ea1816",
    ),
    (
        "contracts",
        "repos/contracts",
        "daa0d9ff6ce855e4f041c30508fe6fd3e76acca5",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "c955a97eef3e87297a98e5d64cea4936ede24f44",
    ),
    (
        "extractor",
        "repos/extractor",
        "1cf6de21723f0a0adba19f971d6a1ff0059cca16",
    ),
    (
        "github",
        "repos/github",
        "f938d47aab802554b25c6368c2a9005ca492b73d",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "451449f249be97e7d273ff389de45ebd3c039976",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "141c4a0a558b94833c6e2b3afa7e365d9621e285",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "812320f9940d00e0f02ab83af53bf60db6983536",
    ),
    (
        "notes",
        "repos/notes",
        "0a5795af73eb6196246cf99a738829265da58e72",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "ccf22eceac9d6397e0eb150cd325bd920ef4ef48",
    ),
    (
        "platform",
        "repos/platform",
        "bf9382693c3e5f542bcc299525d9219f9a55ab24",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "17fa13b138f5916303fa1f2685d2e1eb98d5bd64",
    ),
    (
        "sites",
        "repos/sites",
        "105e702f3c59123990fecebcb4650e1cf0d7f482",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "eb41a361535f320173dc8553158d03cea9c82dd9",
    ),
    (
        "threads",
        "repos/social/threads",
        "258530e2daf4cc9d8bbf1e9dd4395147d262a4c0",
    ),
    (
        "vault",
        "repos/vault",
        "8811c6bf1cc27e4cb7e00d01928e400827a7f8c0",
    ),
    (
        "web",
        "repos/clients/web",
        "71e994de9ef35afbadae8688aa449c0814a7f84a",
    ),
    (
        "x",
        "repos/social/x",
        "da777a94341d5460d46931531488beeceb228286",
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
