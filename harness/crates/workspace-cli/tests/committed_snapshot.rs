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
        "086826c144c92e38df3c5d68fdabd835d2fc034f",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "9d2822932d1f3adf9db70c0732f65ea1dad0583b",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "8e83206e08c8f14d9002baaaee1a71bae5110ef6",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "8e0b54800d525d8833a6d6346b2b3994cc6fbbbe",
    ),
    (
        "contracts",
        "repos/contracts",
        "6d0c927a2c21e54f93b2d293c809460d7119320f",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "c955a97eef3e87297a98e5d64cea4936ede24f44",
    ),
    (
        "extractor",
        "repos/extractor",
        "786e307f04df15c80d3df01a42d5682cd20ecad6",
    ),
    (
        "github",
        "repos/github",
        "00d7c47a39429f9305a73c1bb125698e83b3b3f0",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "9c2fd16d9b9687ceb7e9ea3c35a3708c2412d9ba",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "7ca2763981e5cb8e431f37ca260e167185e3383b",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "812320f9940d00e0f02ab83af53bf60db6983536",
    ),
    (
        "notes",
        "repos/notes",
        "b618685eea2ba6023a58f7c34600ab6bd6bfd710",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "e0dec9cd645a8564b04035194c9a6bc88c87ddd3",
    ),
    (
        "platform",
        "repos/platform",
        "f001c809f86e6ef3b19963b706bb914a86aa61df",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "25c80bea3e3a1b3f08c758b5951700cf03728fe6",
    ),
    (
        "sites",
        "repos/sites",
        "7c9a189bbab473814917b3188930f64a64ef22a8",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "f7266fdfa6ca1e318f643d366e173cb76ebecbec",
    ),
    (
        "threads",
        "repos/social/threads",
        "744f8c9ab0f26f5eb9881c607d46303d08394a9e",
    ),
    (
        "vault",
        "repos/vault",
        "75f564710dfe21bbab29271db32d0d1b9fb899cb",
    ),
    (
        "web",
        "repos/clients/web",
        "901497971f55a5c800278071238ff127c6793d95",
    ),
    (
        "x",
        "repos/social/x",
        "04a7ebd80e4467747e1d7232e9c2ac078562f644",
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
