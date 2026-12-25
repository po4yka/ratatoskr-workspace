# Lifetime of a content capture

A capture of a link or of a document is one operation from the request to the end of its analysis. Three services
move it: Platform accepts it, the extractor saves the text, and Knowledge ends it. Social captures follow
[social-capture-lifecycle.md](social-capture-lifecycle.md) instead.

## Steps

| Step | Reported by | Status | Stage | Results |
|---|---|---|---|---|
| The request is accepted | Platform | `accepted` | | |
| The command is stored | extractor | `queued` | | |
| The text is saved and published | extractor | `running` | `analysis` | `content.document` |
| The analysis is accepted | Knowledge | `succeeded` | | `knowledge.analysis` |

- The extractor puts the operation into `operation_id` of `content.document.extracted.v1` and reports the third step
  in the same transaction. Whoever reads the event with an `operation_id` must end that operation.
- The target of `knowledge.analysis` is `analysis:<uuid>` with the identity that a client reads
  ([analysis-read.md](analysis-read.md)). It is not the identity of a run.
- The two last reports can arrive in either order. The order of `results` means nothing: a client selects by
  `result_kind`.
- Two captures of the same text can wait for one analysis. Each of them has its own end.

## Other ends

| Case | End | Reported by |
|---|---|---|
| The text cannot be fetched or read | `failed` | extractor |
| The document is too large to publish | `partially_succeeded` with `content.document.not_ingested` | extractor |
| The analysis comes later | `partially_succeeded` with `knowledge.analysis.deferred` | Knowledge |
| There is no analysis and none will come | `partially_succeeded` with another `knowledge.analysis.*` code | Knowledge |
| The user cancels before the text is saved | `cancelled` | extractor |
| The user cancels during the analysis | `cancelled`; no further model call starts | Knowledge |
| The operation is silent for too long after the text was saved | `partially_succeeded` with `platform.operation.stale` | Platform |

- `knowledge.analysis.deferred` is the only code that promises a later analysis. When that analysis is ready,
  Knowledge raises the notification `analysis_ready` with `analysis_ref` and `operation_ref`.
- An analysis is deferred when a spend budget is used up, when the model provider needs an operator, or when the output
  bound cut the answer off. It waits in the database of Knowledge without a limit in time, not on the bus: a budget and a
  cut off answer are tried again at the start of the next UTC day, the provider after at most one hour. The capture has
  ended already, so no second report comes.
- A cancel of a capture whose analysis waits ends the wait. Then there is no model call, no notification and no
  second report.
- A cancel stops the capture that it names. Another capture that waits for the same analysis goes on.
- `GET /v1/operations/{operation_id}` has the member `cancellable`. It is `true` while the operation is not
  finished and Platform still holds the work, or the work is a capture that the extractor does or the import of a ChatGPT
  or Claude archive. For every other running operation the cancel route answers `409`
  `platform.operation.not_cancellable`, because no service would obey the request.
- The extractor works on several captures at once. The reports and documents of different captures can arrive in
  another order than their commands.

## A capture that X asks for

`ratatoskr-x` asks for the text of a linked article with the same command. The extractor then leaves `operation_id`
out and ends the operation with `content.document` alone. Knowledge still analyses the document and reports nothing.

Tests: `ratatoskr-extractor/crates/eventing/tests/completion.rs`,
`ratatoskr-platform/crates/operations/tests/analysis_reports.rs`.
