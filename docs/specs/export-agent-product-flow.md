# Export Agent product flow

What the macOS Export Agent guarantees to its user, from a selected folder to a truthful import result. The network side is in
[ai-archive-upload-path.md](ai-archive-upload-path.md).

## Setup and relaunch

- The agent shows whether the Platform origin, the paired device identity, the credential, the selected inbox and the
  immutable archive location are ready. It starts archive work only when all of them are valid.
- A first start without an origin, a pairing or an inbox shows the missing steps and sends no archive and no
  authenticated request.
- The non-secret state survives a relaunch, and work resumes without a new pairing code. Credentials live only in the
  macOS Keychain.
- When the paired identity exists and its credential does not, the agent asks for a new pairing and keeps every
  archive and journal entry.
- A smoke launch proves that the process starts and nothing more. It is never a claim of readiness.

## One pipeline per file

- For each stable file the agent determines the provider and stores the exact bytes in its immutable local store before any
  network delivery. One journal entry binds the provider, the fingerprint, the local record, the queue state and the
  backend operation.
- ChatGPT and Claude entries go independently, each only to the Platform route of its provider.
- An archive with an unknown or ambiguous provider stays local. No upload starts until the user chooses the provider.
- Bytes that were already bound to an operation keep one content identity and create no second operation.

## Interruptions

- The agent stores a checkpoint of candidate processing, upload acknowledgement, retry control and the last valid backend
  observation before it shows progress.
- After a relaunch, a sleep, a network loss or a kill, work resumes with the same provider, fingerprint, operation and local
  archive, without a second prepare. Offline work stays queued with bounded retries.
- A file that appeared while the Mac slept is found by a bounded reconciliation after wake.
- Shutdown stops new work and keeps every state that can be recovered.

## What the user sees and controls

- Pairing, folder, queue, import history and health come from the same durable runtime that does the work.
- The user can retry, pause, cancel, pair again, revoke and authorize a folder. A paused entry sends no request, and its
  local archive stays.
- A terminal completeness comes only from a valid Platform operation result. After a failed or malformed read the
  UI shows the last known observation as last known, and never as a success.
- A new terminal result gives one generic notification, when the user allowed notifications. It holds no provider, path, file name,
  content, hash, count, credential, report reference or backend diagnostic.

Tests: `ratatoskr-export-agent/Tests/AgentCoreTests/ProductRuntimeVerticalFlowTests.swift`,
`ratatoskr-export-agent/Tests/AgentCoreTests/MixedProviderJournalRoutingTests.swift`,
`ratatoskr-export-agent/Tests/AgentCoreTests/PairingOnboardingTests.swift`,
`ratatoskr-export-agent/Tests/AgentCoreTests/ImportNotificationTests.swift`.
