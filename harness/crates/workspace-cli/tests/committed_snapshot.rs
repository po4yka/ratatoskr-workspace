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
        "f238b9e61d436cc8fa991da4c65f5d68d0e87a9b",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "3c57c5bd334362657efb976ce7fa5a2318bba440",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "cb92eb9b65c719a8290454be85246f2344ffd360",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "5895a603951eba244fc0c756865153633cde150a",
    ),
    (
        "contracts",
        "repos/contracts",
        "83e90fd163688496b8d4fcecaec32331fffebad8",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "6fc7822153c1efb48fbbead617d5aa0a8b27942c",
    ),
    (
        "extractor",
        "repos/extractor",
        "ffa94fdbe6d86b6dda70ab63301da137735794e5",
    ),
    (
        "github",
        "repos/github",
        "79770493845abcc55d6d104f35671158f967e9a3",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "2a53cd63f311d6cf111fe16e1d95392c135d58a6",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "b1cf72618c0e3c973c6ec146c87283bcf5cab991",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "06970c6447df3dd6ca0552af0b6ad6ac88c2634b",
    ),
    (
        "notes",
        "repos/notes",
        "cc9674f7f50d5f2ed10952a2907541602f71916a",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "a022265b31118b7f71be13258be6c21a375ebee9",
    ),
    (
        "platform",
        "repos/platform",
        "224dac5d8757297db1b2015c589964c26d55ed44",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "43311877ece30f885f020099293cf5148f37cca1",
    ),
    (
        "sites",
        "repos/sites",
        "3b871dc83f3b97956dedae35410bc6e472451f28",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "d82792bfa07feb2e53b99272e2fae887d8fdd3d2",
    ),
    (
        "threads",
        "repos/social/threads",
        "22fcd464dd36253b3a8b20189bf034fbee635d2b",
    ),
    (
        "vault",
        "repos/vault",
        "cd20529d2c7465c73c83d592135e3f38196d4a10",
    ),
    (
        "web",
        "repos/clients/web",
        "f7e7148128e9878ad477f9aac1828af81f20de45",
    ),
    (
        "x",
        "repos/social/x",
        "53b51454a839d5d763d1d6dd09f21d34e4c7b191",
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
