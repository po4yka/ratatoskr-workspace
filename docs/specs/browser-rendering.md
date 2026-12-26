# Browser rendering

The contract between the extractor and the browser worker: how a render job is requested, what the worker enforces,
and what it returns. Both live in `ratatoskr-extractor`. The worker runs Chromium in its own process, as its own system
user with its own identity on the bus. Platform creates the NATS topology.

## Messages

| Subject | Payload |
|---|---|
| `cmd.content.render.requested.v1` | `render_id`, `operation_id`, `correlation_id`, `tenant_user_id`, one `url`, and `budgets` (`navigation_timeout_ms`, `total_timeout_ms`, `max_dom_bytes`) |
| `evt.content.render.completed.v1` | `render_id`, `final_url`, `dom` (a `BlobRef` with the media type `text/html`), and `evidence`: `hops`, one for each response of the page, with URL, status and media type, and `blocked_requests` |
| `evt.content.render.failed.v1` | `render_id` and one failure `class` |

- The command refuses an unknown field, so nobody can put a cookie, a token, an authorization header or storage
  state into it. No event carries a response body, a cookie, a credential or storage state.
- The worker stores the rendered DOM in its own blob root, as the owner `ratatoskr-browser-worker`. The digest of
  the `BlobRef` matches the bytes.

| Failure class | Cause |
|---|---|
| `policy_blocked` | the URL policy refused the target, a redirect of it, or the page on which the main frame ends |
| `navigation_timeout`, `total_timeout` | the budget of that name ran out |
| `size_limit` | the DOM is larger than `max_dom_bytes`, or the job received more than 64 MiB; no DOM bytes are published |
| `navigation_failed` | the page could not be loaded |
| `browser_unavailable` | Chromium could not start or answer |

Tests: `crates/render-job/tests/schema.rs` in `ratatoskr-extractor`.

## Delivery

- The worker reads the durable work queue `ratatoskr_browser_worker` on `ratatoskr_commands`.
- Delivery is at least once. The worker records each finished `render_id` in the KV bucket
  `browser_worker_completions`. A redelivery of a finished job is acknowledged, publishes nothing and opens no
  context.
- The process ends cleanly after a finite number of finished jobs (default 500), and its supervisor starts it with
  a fresh Chromium.

Tests: `services/browser-worker/tests/transport.rs`, `services/browser-worker/tests/authorized_bus.rs` in
`ratatoskr-extractor`.

## Isolation and limits

- A job makes one navigation in a fresh browser context without any earlier site state. The context is closed when
  the job ends, also after `total_timeout`.
- Every connection of a page goes through a proxy inside the worker. The proxy applies the policy of the extractor to
  scheme, host and port, resolves the name once, checks every address and connects to exactly those. Loopback, private,
  link-local, multicast and metadata addresses are never contacted, whatever part of the page asks.
- `policy_blocked` ends the job without a DOM when the forbidden destination is the page itself: the target, a redirect
  of it, or where the main frame ends. A page that loads and asks for a forbidden destination beside that is a result.
  The attempt is counted in `blocked_requests`, and the DOM has nothing from there.
- WebSocket connections and downloads are denied, to a public address too, and counted. So are image, font and media
  requests.
- The worker has no IPv6. A site that has only IPv6 addresses cannot be rendered.
- On the host, kernel rules for the user of the worker repeat the barrier for a process that ignores the proxy. Of
  loopback it reaches the bus, the resolver and the ports 32768 to 60999, from which Chromium and the proxy get theirs. There it can also
  reach the streaming server of `containerd`, which refuses it ([host-provisioning](host-provisioning.md)). The unit
  does not start without these rules, and limits the memory and the number of processes.
- The two time budgets and the DOM byte limit always end the job. It never hangs.

Tests: `services/browser-worker/tests/renderer.rs`, `services/browser-worker/tests/egress.rs` and `tools/check-browser-unit.sh`
in `ratatoskr-extractor`, and `browser_worker` in `deploy/ansible/molecule/default/verify.yml`.

## Escalation in the extractor

- Rendering is off by default (`render.enabled`). The extractor asks for a render only when all of this is true: the
  direct extraction was rejected on quality, rendering is on, the raw bytes are an empty JavaScript shell with
  almost no text, the host is allowed, and the daily budget has room.
- `render.allowed_hosts` lists exact host names in lowercase. The host of the page is lowercased before the
  comparison, the entry is not. An empty list allows every host.
- `render.max_escalations_per_day` (default 500) limits the renders of one UTC day for all hosts together, also
  when runs decide at the same time.
- A denied escalation sends no command. The run records the quality rejection and the gate that refused.
- The run keeps its lease while its render is outstanding, so no second worker takes it.
- The extractor parses the returned DOM with the ordinary HTML path: the same candidates, evaluator, provenance
  rules and events. The provenance names the rendered artifact.
- When the render fails, the run ends with the failure class of the worker, or with `navigation_timeout` when no
  answer comes in time. When the rendered DOM fails the quality
  check too, the run ends as a quality failure. There is no second render.

Tests: `services/extractor/tests/render_escalation.rs`, `crates/eventing/tests/render_budget.rs` in
`ratatoskr-extractor`.

## Planned

The contract also asks for a limit on escalations for each host, and the code does not have it yet.
