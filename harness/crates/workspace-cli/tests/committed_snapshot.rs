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
        "3e2b792654727c6b2ea597b72262b1454d84eb9d",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "b0f6b845afc2b5f1798ff50649b5776efe4705b8",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "50850dfe8a61270597fd3bfc6e7dfbc80df1862c",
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
        "f6f48f3d789d6af194ce20462042d1672d75a35d",
    ),
    (
        "github",
        "repos/github",
        "c0960d6e91d51ca2a50e4d0cf0e5feca08d51044",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "99c75fd0f28591576977bbf834e434a3d197e8af",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "c39b0cdef5a5e11ed084d331a0273a253ba15601",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "61c659c25bc78fd154e46d3b1ec48c020713df86",
    ),
    (
        "notes",
        "repos/notes",
        "35201de0449a6ffe77c48db80757130f4087ae5a",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "c5d85a13442dfa666c5930077f0f57f05947b0f4",
    ),
    (
        "platform",
        "repos/platform",
        "4af99531a95cb5d422f262c6ec743dd636d42990",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "b06706c8be0ebb9c830a70add7f6262491658803",
    ),
    (
        "sites",
        "repos/sites",
        "d5ef5c2cafe7610c50e9e2597350f8f5785a43ae",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "963ef9b24b77fe7f750656673e2d7df55180b4fb",
    ),
    (
        "threads",
        "repos/social/threads",
        "d999938023001d2717f2155218511c9775c9220c",
    ),
    (
        "vault",
        "repos/vault",
        "51729d7856b76cba375a5b8fd5ee7c4364131e79",
    ),
    (
        "web",
        "repos/clients/web",
        "0176e299404e7b0cf0e0fbb515f983d39b824196",
    ),
    (
        "x",
        "repos/social/x",
        "8d952e25329041a0dacfc18f2b841a2b43f2017e",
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
