# AI-archive facts and conversation analysis

What ChatGPT and Claude publish about a normalized archive, and how Knowledge turns a conversation into an
analysis and a search result. Raw archive bytes never cross this boundary. Deletion and replay are in
[ai-archive-event-lifecycle.md](ai-archive-event-lifecycle.md).

## The facts

`ratatoskr-ai-archive-contracts` defines seven facts:

| Subject | Added or imported | Updated |
|---|---|---|
| Archive | `ai_archive.archive.imported.v1` | none |
| Project | `ai_archive.project.added.v1` | `ai_archive.project.updated.v1` |
| Conversation | `ai_archive.conversation.added.v1` | `ai_archive.conversation.updated.v1` |
| Artifact | `ai_archive.artifact.added.v1` | `ai_archive.artifact.updated.v1` |

- Each subject fact carries its complete normalized subject and the immutable provenance of its import: the
  owner, the archive id, the digest of the raw export, and the parser name and version.
- A consumer can admit one fact alone. Knowledge records the tenant, the archive, the subject, the export
  digest, the parser and the receipt of an updated Artifact even when it missed every earlier fact of that
  archive, and it does not fetch the raw export.
- No fact carries raw export bytes or credentials.
- Of a message, only its text leaves the archive. The reasoning of the model, the calls and the output of tools, standing
  instructions and files without text are named by their kind and size in a `withheld_part`, or for a tool of Claude by the name of the
  tool and the outcome of the call.
- The text of an attachment is a `text` part whose first line names the file. `ratatoskr-claude` takes the text that the export
  holds for the file. An export of ChatGPT holds only the files, so `ratatoskr-chatgpt` sends the text of a file that is plain
  UTF-8 text itself, at most 65,536 bytes of it. A PDF, an office document and an image stay a `withheld_part` there.
- A `text` part holds at most 65,536 bytes and no control character except a tab and line breaks. Both services send a longer
  text of a message as consecutive parts and put a space for each other control character. The description and the
  instructions of a project follow the same rule, but there is one field for each, so a longer one is cut.

Tests: `ratatoskr-contracts/crates/ai-archive-contracts/tests/events.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/chatgpt_export_import.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/attachment_facts.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/message_text_facts.rs`,
`ratatoskr-claude/crates/claude-archive/tests/message_text.rs`,
`ratatoskr-claude/crates/claude-archive/tests/message_text_facts.rs`.

## Analysis of a conversation

- Knowledge admits a valid conversation fact into its durable analysis inbox, analyses it and adds it to search.
- It sends at most 100000 characters of one conversation to the model: first the own text of all messages, then the text of the
  attachments. A text or Markdown part whose first line is `Attachment: <name>` or `Attachment without a name` is the text of an
  attachment. The analysis document keeps the full text, with `in_context` false for a message that the model did not receive in full.
- It then emits `knowledge.ai_archive_analysis.completed.v1` for exactly the owner, the archive, the conversation
  id and the normalized-content digest that it accepted.
- Knowledge also analyses project facts, without a completion event. It keeps archive-import and Artifact facts
  only as receipts.
- An archive producer links a completion only to a revision that it published with those same four values. It
  stores no identifier that Knowledge derived.
- Planned: the delivery of the completion to a producer. Claude holds the linking code, but no durable of the bus
  carries the event to it, and ChatGPT has no linking code.

Tests: `ratatoskr-knowledge/services/knowledge/tests/ingest_bus/lifecycle.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/archive_context.rs`,
`ratatoskr-claude/crates/claude-archive/tests/events.rs`.

## Tombstones

- `ai_archive.subject.tombstoned.v1` is a typed fact that carries the owner, the archive id, the kind and id of the
  subject, the reason, an immutable reference to the deletion evidence, and the time of the observation.
- When Knowledge accepts one, it removes the derived analysis, embeddings and search data of an affected
  conversation. An older delivery of that conversation cannot recreate them.
- The removal never deletes raw evidence that a producer owns, and never implies a deletion wider than the reason.
- The absence of a subject from a later personal or organization export is not a deletion. A producer emits no
  tombstone for it, and Knowledge keeps the derived data.

Tests: `ratatoskr-knowledge/services/knowledge/tests/ingest_bus/tombstone.rs`.
