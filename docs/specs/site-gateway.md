# Site gateway

How `ratatoskr-sites-gateway` maps a hostname to one approved site, what it serves from the current deploy of the
site, what it forwards to Edge, and which headers and limits it applies. Every visitor of a site goes through it.

## A hostname selects one site

- The gateway serves a request only when its `Host`, without case and port, equals a hostname that exactly one
  approved site names, and that site has a current deploy.
- Any other host gets 404 `sites.gateway.unknown_host`, with no byte of any site. A hostname that two sites name
  selects neither. An approved site without a deploy gets 404 `sites.gateway.no_deploy`.
- The gateway's own errors are contract envelopes, with `no-store` and the security headers below.

## The gateway projection

- The sites service rewrites `site.json` of a site, by a temporary file and a rename, on every
  `evt.platform.site_approval.changed.v1` that it consumes through `ratatoskr_sites_approvals`: an approval, a
  withdrawal and a hostname change. `site.json` holds the site id, whether the site is approved, and its hostnames.
  After a withdrawal it lists no hostname. An event that is older than the stored approval changes nothing.
- The gateway reads the projections again every two seconds, so it applies a change within five seconds.

Tests: `services/sites/tests/gateway_projection.rs`, `services/sites-gateway/tests/host_routing.rs` in
`ratatoskr-sites`.

## Static files

- `GET` and `HEAD` answer with the file of that path in the current deploy of the selected site. The `ETag` is the
  SHA-256 of the file, and a matching `If-None-Match` gives 304 with no body. Any other method is 405.
- When the current deploy has no such file, the gateway serves the file of the previous deploy only if the previous
  manifest marks it as content-hashed. This keeps a page that loaded before a switch working. No other file of the
  previous deploy is ever served.
- When the manifest turns the entry fallback on, a path with no file outside `/.ratatoskr/` serves the entry
  document. Otherwise it is 404 `sites.page_not_found`.
- `/.ratatoskr/` is reserved for SDK pages. Every bundle built from the SDK template ships
  `.ratatoskr/sign-in/index.html`. A folder path serves its `index.html`, the answer is `no-store`, and the entry
  fallback never applies.

| File | `Cache-Control` |
|---|---|
| marked as content-hashed | `public, max-age=31536000, immutable` |
| any other file outside `/.ratatoskr/`, the entry document included | `public, max-age=60, must-revalidate` |
| under `/.ratatoskr/` | `no-store` |

Every static response has `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`,
`X-Frame-Options: DENY` and a Content Security Policy. The policy allows scripts, styles, images, fonts and
connections only from the site's own origin, plus `data:` images, with `object-src 'none'`, `base-uri 'self'` and
`frame-ancestors 'none'`.

Tests: `services/sites-gateway/tests/static_serving.rs`, `services/sites-gateway/tests/headers.rs` in
`ratatoskr-sites`.

## Forwarding to Edge

- A path under `/_r/` is forwarded, without the `/_r` prefix, only when it starts with `/_r/v1/sites/<site id>/` and
  that site is the one that the hostname selects.
- Below that prefix only `content/`, `events`, `sessions`, `releases`, `drafts/`, `edits`, `conflicts/`, `library`
  and `knowledge/search` are forwarded. Every other `/_r/` path is 404 `sites.gateway.route_not_forwarded`, and Edge
  gets no request.
- The gateway removes every inbound header that starts with `x-ratatoskr-` and adds no identity.
- It removes the inbound `X-Ratatoskr-Client-IP` too, and sets it to the value of `CF-Connecting-IP` when that is one
  valid address.
- It connects to Edge from its configured loopback source address, by default `127.0.0.83`. Edge uses
  `X-Ratatoskr-Client-IP` only on a connection from that address (`RATATOSKR__SITES__GATEWAY_PEER`). On any other
  connection it ignores the header and uses the peer address. Edge never passes the header to a service.
- Edge's status, headers and body come back unchanged, except for connection headers and `x-ratatoskr-*`.
- Request and response bodies are streamed and never buffered. A `text/event-stream` response reaches the client
  event by event, in order, within 100 ms of Edge sending it, without `Content-Encoding`. The idle read timeout of
  60 seconds is longer than Edge's keep-alive interval of 15 seconds. `Last-Event-ID` reaches Edge unchanged.

Tests: `services/sites-gateway/tests/forwarding.rs` in `ratatoskr-sites`,
`crates/public-api/tests/client_ip_trust.rs` in `ratatoskr-platform`.

## Limits

- One token bucket for each client: 20 requests a second with a burst of 60. The key is `CF-Connecting-IP`, an IPv6
  address by its /64 network, and it is used for nothing else. Requests without a valid address share one bucket.
- A client over its budget gets 429 `sites.gateway.rate_limited` with `Retry-After`. Other clients are not affected.
- The cap of a `/_r/` body is 1 MiB by default. A request that declares a longer body gets 413
  `sites.gateway.body_too_large` and is never forwarded. A body without a declared length is streamed and cut off at
  the cap.

Tests: `services/sites-gateway/tests/limits.rs` in `ratatoskr-sites`.
