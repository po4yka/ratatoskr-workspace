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
        "a589c56c38926c30f571114b043af4e400d596c6",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "d2b458ba11ed3229d1f1d95462cf92d71b98d5aa",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "8f9d5e49fae067bf5e631275b5d5a3b68396981b",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "5385f446fff740ccfd0f02e4458c81661139ef18",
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
        "d24b5ddac53ea5f8be7f1cf0a4dd0232dd8b2f3b",
    ),
    (
        "github",
        "repos/github",
        "5c9f58897aa99841e3e85a187a5a83a0bd699f2e",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "257faabc47b907075800fa391c5f44af50b2c9c0",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "1bd8af1a5ea71c0013d6b7c5d2acd6d129c09dfd",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "66c21ea5ce83da7ef537af092c8bc1369b10b3c0",
    ),
    (
        "notes",
        "repos/notes",
        "48c9c45034cbbb38d6f1703f9e26d927cbbf55a5",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "bb321a3886b8578b30744ac9a662e981e0f8e4fb",
    ),
    (
        "platform",
        "repos/platform",
        "8e0d6ef302eacbd08ff3aee0ba4083d0ce34ca24",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "a51f4ec84bf9ad01eade9a75609a35d1250b57f7",
    ),
    (
        "sites",
        "repos/sites",
        "c766dcc2d7f3f604e464c2dfc6853cfac07f3ff3",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "2db334c44e2c07d23261a5a5123778431d1e92d5",
    ),
    (
        "threads",
        "repos/social/threads",
        "959309326e37d4437d1cddbbadfd032dc9c2e7a5",
    ),
    (
        "vault",
        "repos/vault",
        "46f0bac791a2e14fc16d8ace01ebca1f8423b233",
    ),
    (
        "web",
        "repos/clients/web",
        "8b8cedd672d30152071c3b224024121d9c10ebd4",
    ),
    (
        "x",
        "repos/social/x",
        "8ec165ab7a2911121f7d991148a297f9d51f9594",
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
