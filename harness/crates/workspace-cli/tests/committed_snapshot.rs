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
        "2843a288e83f03896a7ae2291a826d78c1679ed3",
    ),
    (
        "channel-digests",
        "repos/integrations/channel-digests",
        "35c990acf7cd143f67a5b52f89bc77823b2b700a",
    ),
    (
        "chatgpt",
        "repos/ai-archive/chatgpt",
        "14e6f36bee14526fa611695e4a5aaf11edc1976b",
    ),
    (
        "claude",
        "repos/ai-archive/claude",
        "95f1970f79982d1dc72df939d5edd17f556b8afc",
    ),
    (
        "contracts",
        "repos/contracts",
        "3f09d3dba65ec74a8ed434bce2c76ffdbeb46c34",
    ),
    (
        "export-agent",
        "repos/clients/export-agent",
        "f6d77ac3bfb46b86c5efd04caeb4add95a322c10",
    ),
    (
        "extractor",
        "repos/extractor",
        "d37b10061ce5a027d7f635ebdf63f480e76f482c",
    ),
    (
        "github",
        "repos/github",
        "7bd7c35577703dc9af38fd9ffeb2ac509920c45f",
    ),
    (
        "instagram",
        "repos/social/instagram",
        "514fba6b8c2d661a906328f3b6223ab8bd298e83",
    ),
    (
        "knowledge",
        "repos/knowledge",
        "6b4c34c18695e2e677f76678334e50de17710517",
    ),
    (
        "mobile",
        "repos/clients/mobile",
        "587ff86f7c663cc12e66110e6879fdcd9c6cba0e",
    ),
    (
        "notes",
        "repos/notes",
        "f1e301fc38a24408995012626697de328ed38d57",
    ),
    (
        "obsidian-plugin",
        "repos/clients/obsidian-plugin",
        "c5d85a13442dfa666c5930077f0f57f05947b0f4",
    ),
    (
        "platform",
        "repos/platform",
        "d9579ae08eaea87f5e3bee3c8ac42d5c72683f90",
    ),
    (
        "site-sdk",
        "repos/clients/site-sdk",
        "6b00d063170b744d180fb92acb558f04223b82dd",
    ),
    (
        "sites",
        "repos/sites",
        "453be9889530bbf88ef245d5aafd1596c242eb57",
    ),
    (
        "telegram",
        "repos/integrations/telegram",
        "06ab03250f5d4f8d7115319d8862e87af1bbb0f9",
    ),
    (
        "threads",
        "repos/social/threads",
        "4f044b110f52a9f278858cd1e90af77021b68352",
    ),
    (
        "vault",
        "repos/vault",
        "b6413ce4fadb19c8d608bbcf1eb1bbdcd8e26d51",
    ),
    (
        "web",
        "repos/clients/web",
        "7e12098361c33a0c0f638f7f48b73ffec5c2e7f4",
    ),
    (
        "x",
        "repos/social/x",
        "072fb992aff1af22b704eed84a12730cb2597108",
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
