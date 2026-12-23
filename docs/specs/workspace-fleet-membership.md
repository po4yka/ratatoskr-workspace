# Workspace fleet membership

Which product repositories the snapshot pins. A repository that joins the fleet joins here, and
[workspace-snapshot](workspace-snapshot.md) describes how the snapshot is checked.

The manifest declares exactly these twenty-one repositories. Each has a `.gitmodules` entry, a gitlink and a row in
`workspace.lock`. The remote is `https://github.com/po4yka/ratatoskr-<id>.git`.

| Id | Path |
|---|---|
| `browser-extension` | `repos/clients/browser-extension` |
| `channel-digests` | `repos/integrations/channel-digests` |
| `chatgpt` | `repos/ai-archive/chatgpt` |
| `claude` | `repos/ai-archive/claude` |
| `contracts` | `repos/contracts` |
| `export-agent` | `repos/clients/export-agent` |
| `extractor` | `repos/extractor` |
| `github` | `repos/github` |
| `instagram` | `repos/social/instagram` |
| `knowledge` | `repos/knowledge` |
| `mobile` | `repos/clients/mobile` |
| `notes` | `repos/notes` |
| `obsidian-plugin` | `repos/clients/obsidian-plugin` |
| `platform` | `repos/platform` |
| `site-sdk` | `repos/clients/site-sdk` |
| `sites` | `repos/sites` |
| `telegram` | `repos/integrations/telegram` |
| `threads` | `repos/social/threads` |
| `vault` | `repos/vault` |
| `web` | `repos/clients/web` |
| `x` | `repos/social/x` |

- `ws manifest check` fails with `manifest.repository.missing` and the id when one of them is absent, and with
  `manifest.repository.unexpected` when the manifest declares another one.
- `committed_snapshot.rs` holds the audited path and commit of every repository. A pin change edits it too.

Tests: `harness/crates/workspace-cli/tests/committed_snapshot.rs`,
`harness/crates/workspace-core/tests/manifest.rs`.
