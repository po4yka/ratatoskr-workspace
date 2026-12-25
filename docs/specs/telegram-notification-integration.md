# Telegram notifications

How a notification that a service raises becomes a Telegram message. Producers raise a fact; only
`ratatoskr-telegram` decides about the delivery.

## Route

- A producer publishes `platform.notification.raised.v1` on `evt.platform.notification.raised.v1`. It never sends a
  Telegram command and never calls the Bot API.
- Only Platform, Knowledge, Sites, Vault, GitHub, Threads, X and Channel Digests may publish it. For an operation, Platform
  alone raises `operation_failed`: the service that did the work reports the end and raises nothing.
- Platform raises none when Edge gave the caller the failure in its answer, and none for a capture that the bot sent,
  because the bot shows the end in its own message. It raises none for a sync that ended with
  `github.sync.reauthorization_required` either, because GitHub Catalog has told the owner already.
- Telegram decides whether, when and to which verified chat the fact goes. An enabled preference of a linked
  user gives one authorized outbound message for each eligible configured chat.
- For a class that the user disabled, Telegram records a suppression and sends no Bot API request.

## Topology

- Platform creates and checks the pull consumer `ratatoskr_telegram_notifications` on `ratatoskr_events`. Its
  filter is exactly `evt.platform.notification.raised.v1`. Start Platform first.
- The NATS identity of Telegram can inspect, fetch from and acknowledge only that durable. It cannot create or
  replace a consumer, choose another filter or publish a domain message.
- While the durable is absent or has another configuration, Telegram is not ready. With a matching durable it
  resumes at its cursor.

## Classes

| Class | Raised by | When |
|---|---|---|
| `analysis_ready` | Knowledge | an analysis that was deferred when its capture ended is ready |
| `analysis_ready` | Channel Digests | a scheduled digest is ready. The text has the last day of its period and a link to the web client |
| `budget_reached` | Knowledge | a spending limit refused a model call; once for each limit and period, to the user of that call |
| `budget_reached` | X | the credits of the X app or the daily limit of X reads stopped the bookmark sync; once until a sync finishes |
| `operation_failed` | Platform | an operation ended as `failed`, or was silent for too long |
| `operation_failed` | Sites | the automatic rebuild of a site failed, which is no operation; once until a build succeeds |
| `operation_failed` | GitHub, Threads | the provider refused the stored token; once until the account is connected again. The text names the command |
| `operation_failed` | Channel Digests | the Telegram session was refused, to each owner with an active subscription; once until a session works |
| `operation_failed` | Channel Digests | a scheduled digest failed; once for each reason until a scheduled run ends well |
| `operation_failed` | X | the bookmark sync needs a new connection, correct keys of the app or a full pass; once until a sync finishes or the account is connected again |
| `backup_outcome` | Vault | a backup began to fail, or a source replaced its whole history; once for each subject, to each user who has the repository in the catalog |
| `site_published` | Sites | a release that somebody asked for became current |

- The registry of the contract also has `operation_completed`, `watch_triggered` and `archive_imported`.
  No service raises them yet.
- `/settings` of the bot switches each class of the registry.
- A notification that names an analysis shows the analysis itself, which Telegram reads as the recipient. Every other
  one, the digest included, shows the title and the detail that the producer wrote.
- A class has one switch for all its producers. So `/settings notification analysis_ready off` also silences the digest.

## No duplicate message

- The delivery key is the notification id, the recipient and the target chat. The id of the bus event is not
  part of it.
- A redelivery, or the same notification in a second envelope, creates no second message for the same chat. Both
  transport deliveries are acknowledged.

Tests: `services/dispatcher/tests/notifications.rs` in `ratatoskr-telegram`.

## Composed profile

- `integration/run-telegram-notification.sh` is the TG-010 profile. Identities, updates, credentials, Bot API
  answers, notifications and operation events are synthetic. It uses no production credential, real chat or
  private content.
- It proves the article path from an admitted update, through Platform operation progress, to the final Telegram
  message. It also proves one enabled delivery and one suppression.
- Teardown removes only the containers, ports, databases, streams and volumes of its own task namespace.
- The evidence record names the exact source revisions and the executed checks. It separates structural systemd
  validation, the local composed run, hosted CI and live deployment.
- A green profile is not proof of webhook registration, real-chat delivery or operation on the live host. The
  record names those as not performed.

Tests: `integration/tests/telegram_notification_profile_test.sh`.
