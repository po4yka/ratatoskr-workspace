# AI-archive import completeness

When ChatGPT and Claude call an import complete, what they do with a project knowledge file, and what an account still
holds after one of its cumulative exports is deleted. Users see the result in the Platform operation, the owner sees
it in search.

## Gaps

A gap names something that the export contains or references and that the importer could not store or model. The absence of
an optional section is not a gap, so ChatGPT never produces `projects_not_observed`, `canvas_not_observed` or
`assets_not_observed`.

| Gap | Producer | Meaning |
|---|---|---|
| `unrecognized_record` | both | A record that the parser does not model. It stays in the raw archive. |
| `missing_file` | both | A declared or referenced file without verified bytes. |
| `quarantined_file` | Claude | A project knowledge file that failed its verification. |
| `incomplete_import` | Claude | The import is not proven complete, and no other gap says why. |
| `unreadable_record`, `unrecognized_file`, `unreadable_file`, `ambiguous_file`, `missing_message_tree`, `unlinked_message`, `unreadable_time`, `replaced_character`, `missing_part` | ChatGPT | One kind of loss each while a real export was read. `docs/specs/chatgpt-consumer-export.md` of `ratatoskr-chatgpt` says when. |

- `AiGapKind` is an open token in the contract, not a closed list.
- An export with conversations only is `complete`, and its operation is `succeeded`. The operation is `succeeded` only
  when completeness is `complete`.
- An export with an unrecognized record or a missing file ends `partially_succeeded` with the warning
  `ai_archive.import.incomplete`.
- ChatGPT reads every archive as the real export, unless its root has the file `ratatoskr-synthetic-export.json`. Only the
  synthetic archives of the tests have it, and only they can have an `assets.json`.
- For a synthetic archive ChatGPT checks the declarations of `assets.json` against the extracted artifacts and the
  blob store. It stores a verified asset. A declared asset without verified bytes, such as a file that the archive
  does not contain, is a `missing_file` gap.
- An `assets.json` that cannot be parsed fails the import permanently with `chatgpt.archive.invalid`.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/import_state.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/chatgpt_export_import.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/archive_asset_evidence.rs`,
`ratatoskr-claude/crates/claude-archive/tests/completeness.rs`.

## Claude project knowledge files

The Claude importer ingests every project knowledge file of a parsed archive, in file order, before it builds the
completeness report, and it passes the outcomes to that report.

| Outcome | Condition | Effect |
|---|---|---|
| `Verified` | The inline bytes match the declared media type and the declared sha256. | The bytes are stored under `sha256/<digest>`. The `project_sources` row carries `blob_ref`, `content_hash` and `byte_size`, with `locally_backed_up = true`. No gap. |
| `Quarantined` | The bytes fail a check, for example a digest that does not match. | `blob_ref` names the kept evidence and `locally_backed_up` is false. |
| `ReferencedOnly` | The file carries no bytes. | No blob, and `locally_backed_up` is false. A later export that carries the bytes sets `blob_ref` and `locally_backed_up`. |

- The blob of a verified file is registered under the digest lock of [blob-references.md](blob-references.md). If an
  eraser removed it between ingest and registration, it is stored again. The importing export then observes the source.
- A quarantined or missing file makes the report `assets_partial`, and the operation ends `partially_succeeded` with
  `ai_archive.import.incomplete`.
- A storage error of the ingestor is a retryable import error. It is never a permanent failure and never a file that goes
  missing silently.
- A project is `locally_backed_up` exactly when it has at least one knowledge file and every one of them is `Verified`.

Tests: `ratatoskr-claude/crates/claude-archive/tests/knowledge_file_import.rs`.

## Deleting one of several cumulative exports

Exports are cumulative. A project, a conversation, a message and a content part exist once per account in both importers, and a
conversation or project is announced under the first export that saw it. When a privacy deletion removes an export:

- Records that a retained export still observes stay (action `retain_evidenced`). Everything below happens in the
  transaction that removes the rows, together with the tombstone.
- Every surviving project and conversation whose current content digest no retained export presented is rebuilt before
  it is announced: a project from its newest retained version, a conversation from its retained versions in export
  order. Rows, content parts, revisions and snapshots then hold only retained content.
- Each export records the digest of the version of every project and conversation that it presented. One snapshot per
  distinct version stays while some export names it.
- A source or knowledge file that no retained export observed is removed, and its blob is queued for removal under the
  digest lock. A source that a retained export observed stays.
- Every project, conversation and artifact that stays and whose latest announced fact names a deleted archive gets an
  `updated` fact with its rebuilt content. The provenance of the fact names the earliest retained export that
  presented the current content, ordered by `received_at` and then by the export identifier. The fact is stamped one
  millisecond after the archive tombstone, so the pump publishes it afterwards.
- A survivor whose latest fact already names a retained archive is not announced again.
- The `ai_archive.archive.imported.v1` rows of the deleted exports leave the outbox with their exports.
- Knowledge applies the tombstone to the whole import, and then takes the new facts. A word from a conversation that a
  retained export holds is found again. The text of a deleted export never reaches Knowledge after the tombstone.
- The rules hold for the oldest, the middle and the newest export. No row, part, revision, snapshot or blob keeps a byte
  of the deleted text.
- A deletion of the whole tenant leaves no snapshot.

[fleet-deletion-delivery.md](fleet-deletion-delivery.md) states which owner receives each tombstone.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/privacy_deletion_survivors.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/privacy_deletion_survivor_content.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/cumulative_exports.rs`,
`ratatoskr-claude/crates/claude-archive/tests/privacy_deletion_survivors.rs`,
`ratatoskr-claude/crates/claude-archive/tests/privacy_deletion_survivor_content.rs`, and flow F6 of
`integration/native/run.sh`.
