# Telegram assertion key

The Telegram services sign identity assertions with an Ed25519 key, and Edge verifies them. This is how the operator creates the key
and installs both halves.

## The commands

- `ratatoskr-telegram-webhook assertion-key generate <path>` creates `<path>` with mode 0600 and refuses an existing file. It writes a new seed as 64
  lowercase hexadecimal characters and a newline, and prints the public key on one line, in base64 (standard alphabet,
  padded).
- `ratatoskr-telegram-webhook assertion-key public <path>` reads a seed file in the format that the services read, and prints that
  public key and nothing else on stdout.
- Neither command prints the seed on any stream.
- The published test vector is RFC 8032 section 7.1, test 1. The seed
  `9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60` gives the public key
  `11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=`. Platform's verifier and its configuration check V14 accept that key.

Tests: `ratatoskr-telegram/services/webhook/tests/assertion_key.rs`,
`ratatoskr-telegram/crates/platform-api/tests/assertion_key.rs`,
`ratatoskr-platform/services/edge/tests/deployment_profile.rs`, and flow F3 of `integration/native/run.sh`.

## Installation

1. Generate the seed on the host.
2. Install it at `/etc/ratatoskr/secrets/telegram-platform-signing-key` as `root:ratatoskr-telegram-secrets` with mode `0640`.
3. Paste the printed public key into `/etc/ratatoskr/edge.conf` as `RATATOSKR__IDENTITY__ASSERTION_KEY`.

- `deploy/README.md` of `ratatoskr-telegram` and of `ratatoskr-platform` give the exact commands.
- `deploy/systemd/edge.conf.example` and `.env.example` of `ratatoskr-platform` have
  `RATATOSKR__IDENTITY__ASSERTION_KEY=CHANGE-ME` as an active line, with a comment that names the command. Without the key,
  `telegram.mini_app` is unavailable and `/v1/sessions/telegram` answers 401.

## Integration scripts

`integration/run-telegram-library.sh` and `integration/run-telegram-notification.sh` use these commands. They must not derive the key with
`openssl genpkey` and `xxd`, because LibreSSL on macOS does not support that reliably. The contract tests fail when a runner contains
`genpkey` or `xxd`.

Tests: `integration/tests/telegram_library_profile_test.sh`,
`integration/tests/telegram_notification_profile_test.sh`.
