# Article analysis

What Knowledge promises about the analysis of an extracted article: it is bound to one version of the source, checked and
grounded.

## Bound to the source

- Every analysis names the source document identifier and its content digest, the versions of the analysis contract, the
  prompt, the context builder and the model policy, and the source block indexes that it used.
- Knowledge reads the Document IR that it was given. It never fetches the source and never reads tables of the Extractor.
- The same source identifier with another content digest creates a separate run, and the earlier result stays.

## The result

- A result holds one summary of 1 to 2000 characters and 1 to 10 key points of 1 to 500 characters.
- Each key point cites 1 to 8 different block indexes that the model was shown.
- An unknown field, a missing, repeated or absent block index, or a value outside a limit rejects the result.

## The model is not trusted

- Knowledge stores each raw response as a content-addressed blob of its own before it parses it, validates it
  independently and records every attempt.
- One delivery makes at most two provider calls: the first, and one more after an eligible transient failure or for the repair of
  an invalid result. Both attempts and both raw responses stay recorded, and only the validated result succeeds.

## Tests need no provider

The default tests and CI use a deterministic fake provider. They need no credential, network call, token charge, event
publication or search index.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/article.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/pipeline.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/pipeline_flow.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/deterministic_provider.rs`.
