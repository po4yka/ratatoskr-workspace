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
        "9f6f766a964bb637b5ec2a9e9b15a2424936ae0b",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "3dbf45306eef3fef2d54e4e2f02dc69e3bfaca41",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "6eac27a53ea819d478a477e6cd81637169063751",
    ),
    (
        "contracts",
        "repos/contracts",
        "0e079f12ca0b82277415fa5b27c89c56534a28ce",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "6fc7822153c1efb48fbbead617d5aa0a8b27942c",
    ),
    (
        "extractor",
        "repos/extractor",
        "c13d2d33f9bf11e870dad92e1c0048f3e5f1442e",
    ),
    (
        "github",
        "repos/github",
        "e671b2c9a0e2987f7b7d5976c4272ee03ddd2dbc",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "739da024693bb433409388d125920bcce4bfb420",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "e47ddd73757a916874917387d9bde683dacec58f",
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
        "4ab7925734ffae4ce6fe2b95b52bf9b62d85dfe7",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "43311877ece30f885f020099293cf5148f37cca1",
    ),
    (
        "sites",
        "repos/sites",
        "825a6d5d1ed8997a09a0df0ec24aa7939a4fd6b5",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "5d1621a90b3fb96e26f6545da22a1fe808ee3e18",
    ),
    (
        "threads",
        "repos/social/threads",
        "00d35d914c633d889a592560a05a7bf3af697ffb",
    ),
    (
        "vault",
        "repos/vault",
        "cd20529d2c7465c73c83d592135e3f38196d4a10",
    ),
    (
        "web",
        "repos/clients/web",
        "d3a480e8074778902593310da4f2a7af5fddc0db",
    ),
    (
        "x",
        "repos/social/x",
        "8c49b39feb241f17c46efe68f1e0678abcf5ee0e",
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
