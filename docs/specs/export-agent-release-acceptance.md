# Export Agent release acceptance

The evidence that an Export Agent build needs before it is published and called installable. No release is published yet;
[assemble-export-agent-product.md](../plans/assemble-export-agent-product.md) holds the open steps.

## Source

- A release names the exact revisions of Contracts, Platform, ChatGPT, Claude, the Export Agent and this workspace that passed
  the synthetic product flow, as the changeset records them. The source of the artifact is part of the
  recorded Export Agent revision. A dirty, local-only or moving revision is never published.
- The `distribution` workflow of `ratatoskr-export-agent` refuses, before it signs anything, a source that is not a full 40-hex commit
  or whose release tag is not an annotated tag `v<version>` on that commit. It does not read the changeset:
  the owner checks the recorded evidence before the run.

## Trust

- A published application has the stable product identity, the exact sandbox entitlements, a hardened Developer ID
  Application signature with a secure timestamp, an accepted and stapled notarization ticket, a valid signature check and a
  passed Gatekeeper assessment.
- The three entitlements are the app sandbox, user-selected files with read and write access, and the network client.
- A missing owner credential or a failed check publishes nothing. The workflow then prints the names of the missing secrets.
- The release holds one ZIP and its SHA-256 checksum. An existing release of the same tag is never overwritten.

## Clean machine

- A release is accepted only after its published ZIP was installed on a compatible clean Mac and passed: first launch, folder
  authorization, pairing, relaunch, a synthetic upload with a terminal status and the archive still kept locally,
  navigation to the manual update, and uninstall or rollback.
- The record keeps Apple trust, clean-machine behaviour and workspace integration apart. An ad hoc or development build
  that passed on the build Mac is never called notarized, published or clean-machine verified.

## Updates

- The manual update action opens `https://github.com/po4yka/ratatoskr-export-agent/releases/latest`, which must show the
  accepted version with its ZIP and checksum. A workflow artifact with temporary retention is never the only channel.
- While no accepted release exists, the application and the documents do not say that a download is available.

Tests: `ratatoskr-export-agent/Tests/Distribution/WorkflowContractTests.sh`,
`ratatoskr-export-agent/Tests/Distribution/OwnerSecretValidationTests.sh`,
`ratatoskr-export-agent/Tests/Distribution/EntitlementsPolicyTests.sh`,
`ratatoskr-export-agent/Tests/Distribution/CleanMachineAcceptanceTests.sh`.
