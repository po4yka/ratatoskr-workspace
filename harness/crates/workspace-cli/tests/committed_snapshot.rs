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
        "9e5a2eb95da8fc6de275af098f25135dc55b2a54",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "0c7ed2e28db3e26efe2ad993060fc7acb2299230",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "39f6fdf334dee6ec84db6622b2d87a7383d8423c",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "976e36c74113db59eeb3557386204e619360669d",
    ),
    (
        "contracts",
        "repos/contracts",
        "07e556c54b702f70137860d53cacd18e63926edc",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "5ed782638bf5f7672d9f3a7919235b41d09794b8",
    ),
    (
        "extractor",
        "repos/extractor",
        "ca5fdfb7c368b0faa489c204c25af6989a362f1c",
    ),
    (
        "github",
        "repos/github",
        "9bb419acb89f2b46252e9a2f312ad7c64913d273",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "065180e0986bb5dab2227b56f71178ee98f331b1",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "63649b298bd18abb699064174ea6becbbd195c9d",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "83ef89206c344c175cefa455796bb95bcc874527",
    ),
    (
        "notes",
        "repos/notes",
        "be6b6a8b1b559c9d945ab0255d440ac3d98db360",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "c5d85a13442dfa666c5930077f0f57f05947b0f4",
    ),
    (
        "platform",
        "repos/platform",
        "f7ecd266d03b82feee4e0a7299d9f09ab2f8d77d",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "b06706c8be0ebb9c830a70add7f6262491658803",
    ),
    (
        "sites",
        "repos/sites",
        "90bc12a2d86e757a490caff870e38f8d81889cef",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "9912450390a5d3ee3b43e4de0e12ad335d93d04a",
    ),
    (
        "threads",
        "repos/social/threads",
        "524bb348bb6e24c0382db75f8bba191680153d41",
    ),
    (
        "vault",
        "repos/vault",
        "60c94a56a4432faf7fc9e684425f920eb045709e",
    ),
    (
        "web",
        "repos/clients/web",
        "30b902404995b6bb2e44ed2514a37ed0cef03697",
    ),
    (
        "x",
        "repos/social/x",
        "6ff99c6631f4113b098c4e98813831762eabe080",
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
