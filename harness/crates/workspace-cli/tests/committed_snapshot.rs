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
        "688b62bbdba088553991aec1664248deedb42428",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "d210aabd4602316d07e752fc9d5af95c0d5cde18",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "e16b02edd293f52b5383a59626b77c8d84f078df",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "422127f74db0fd57614ef0411edbe34d809e8578",
    ),
    (
        "contracts",
        "repos/contracts",
        "79129a2cb7527ffe970cbdf6cd111f3d14e6f441",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "5ed782638bf5f7672d9f3a7919235b41d09794b8",
    ),
    (
        "extractor",
        "repos/extractor",
        "eec0b79a82783fdb0cc1d83e493601040255dcb6",
    ),
    (
        "github",
        "repos/github",
        "5d952c41788b2b1702d4e8aa55502dc0f58ec37a",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "9aca35814bdae9c1a599d01b53decf04c7e3da35",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "e0d283afd592406b57048842f458f828c79eb12b",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "61c659c25bc78fd154e46d3b1ec48c020713df86",
    ),
    (
        "notes",
        "repos/notes",
        "0e8ac73e8c11d6098ceacdc54c6b9b68c299718b",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "c5d85a13442dfa666c5930077f0f57f05947b0f4",
    ),
    (
        "platform",
        "repos/platform",
        "553fd7b154f5ad18ad7bef4acab11ecf29e2e0ce",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "b06706c8be0ebb9c830a70add7f6262491658803",
    ),
    (
        "sites",
        "repos/sites",
        "d6730b4f02f9e6daf0adbf140cea378c2a4c30a8",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "78de20f9a4d15ab849873135993b0b128846ffb6",
    ),
    (
        "threads",
        "repos/social/threads",
        "d26596e930fde42d8ecd32c84c9cc575f1da4c30",
    ),
    (
        "vault",
        "repos/vault",
        "51729d7856b76cba375a5b8fd5ee7c4364131e79",
    ),
    (
        "web",
        "repos/clients/web",
        "b6108cea940df1c07f7af5ccadd8a00244a00cf7",
    ),
    (
        "x",
        "repos/social/x",
        "0a8ca04326af7f0df05bf2c3b7960fe6be3ef2e9",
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
