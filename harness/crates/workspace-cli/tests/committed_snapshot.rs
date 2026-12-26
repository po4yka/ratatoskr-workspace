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
        "d210aabd4602316d07e752fc9d5af95c0d5cde18",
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
        "2b219e9e5cd548f819c59401c5807921c9b9e5ac",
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
        "d4637e8a3507a14e4146c63fb422e74a32ba460a",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "61c659c25bc78fd154e46d3b1ec48c020713df86",
    ),
    (
        "notes",
        "repos/notes",
        "84a1b37fae58599e391c345a2524c7c952988958",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "c5d85a13442dfa666c5930077f0f57f05947b0f4",
    ),
    (
        "platform",
        "repos/platform",
        "a22602aab61ccad073ed4cf5d0e68ee5b87aaab0",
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
        "e4f9f588234ef6199d41cd4c29e5b09ab7594db6",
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
        "133402932a039e5602886ab72257741665047d84",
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
