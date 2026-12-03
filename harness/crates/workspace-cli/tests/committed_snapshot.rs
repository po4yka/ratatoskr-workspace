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
        "043e55bf72d49f3986d62a563da2514bb1c10146",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "35c35e3dcf5660dd75b08e1601eba99331acf2c9",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "4d4fe32fbc199adf0cdb39ae00cf6b962f50e16d",
    ),
    (
        "contracts",
        "repos/contracts",
        "10032a5d1b347644fbdb370fc30e3c3ad4d6a8db",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "c955a97eef3e87297a98e5d64cea4936ede24f44",
    ),
    (
        "extractor",
        "repos/extractor",
        "772775b81abe471b12f512ec1c78ca4499266981",
    ),
    (
        "github",
        "repos/github",
        "d8daeb854cd3dbe92f1f645ce9d36bed93c69a50",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "2ebb9ae73336862e70cbcd87413a570bd91bb0ad",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "adab8b042ad32dc029c9e12a9c609fceaff28381",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "812320f9940d00e0f02ab83af53bf60db6983536",
    ),
    (
        "notes",
        "repos/notes",
        "f66fb90e8edca1b6b3190def01194d901352ed59",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "ccf22eceac9d6397e0eb150cd325bd920ef4ef48",
    ),
    (
        "platform",
        "repos/platform",
        "498a386f2a2203605f940662797299039feca37b",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "17fa13b138f5916303fa1f2685d2e1eb98d5bd64",
    ),
    (
        "sites",
        "repos/sites",
        "b2181d3bdb431f36bef9a04691f802d6a7c6a9bf",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "b7504d8fdbe1f21c3e5f0411acd6108ba5b67fca",
    ),
    (
        "threads",
        "repos/social/threads",
        "b462793dcd474cbbccfb08a692a925b5bdb97bba",
    ),
    (
        "vault",
        "repos/vault",
        "29e786f8e3f7e18b50f73504d7e140cb7b7f7e03",
    ),
    (
        "web",
        "repos/clients/web",
        "71e994de9ef35afbadae8688aa449c0814a7f84a",
    ),
    (
        "x",
        "repos/social/x",
        "ce0f19778411c1c60a06f159c3952ea4023b1217",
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
