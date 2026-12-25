# Web client hosting

How the pages of the web client and the public API share one origin on the host. `deploy/ansible/roles/web_client/`
does this, and [ADR-0014](../adr/0014-web-client-behind-nginx.md) says why. What the client publishes is in
`docs/specs/release-bundle.md` of `ratatoskr-web`.

## The path of a request

1. `cloudflared` ends TLS and sends the hostname `ratatoskr_web_hostname` to `http://127.0.0.1:8184`.
2. nginx listens there, on loopback alone. Nothing of nginx listens on port 80.
3. nginx sends `/v1/` to Edge on `127.0.0.1:8080` and answers every other address from the bundle.

The hostname is also Edge's `RATATOSKR__IDENTITY__WEB_ORIGIN` and `RATATOSKR__IDENTITY__PASSKEY_RP_ID`, and the base of
the links that the Telegram bot sends. The playbook sets the three values from the one variable.

## The API

- nginx changes neither the request nor the answer. It adds no header to an answer, has no size limit, compresses
  nothing and keeps nothing: a chunk of an upload and an event of a stream pass as they arrive.
- A request may take 310 seconds without a byte in one direction. Edge ends a request after 300 seconds, so the answer
  about a timeout is the one of Edge.
- Without Edge the answer is a `502` of nginx, and it is not JSON.
- No other path of Edge is reachable: `/health/`, `/metrics` and `/version` give the page of the client.

## The pages

| Address | Answer | `Cache-Control` |
|---|---|---|
| `/assets/<file>` | the file of the current release, else of the previous one, else `404` | `public, max-age=31536000, immutable` |
| `/.well-known/…` | `404` | |
| another file of the bundle | the file | `no-cache, no-transform` |
| any other address | `index.html` with `200`, because the client has its own routes | `no-cache, no-transform` |

- Each file has the security headers of the pinned client, `deploy/nginx/security-headers.conf`, unchanged. The `404`
  of a missing asset has them too.
- `no-transform` keeps Cloudflare from adding a script to a page. The Content Security Policy would refuse it.
- Text, scripts, styles and SVG pictures are compressed with gzip.
- nginx writes no access log. `/var/log/nginx/error.log` gets only critical errors, so no address of a page or of the
  API is on the disk.

## A release

- The bundle is the file `web-bundle.tar.gz` of the artifact of the pinned commit. Preflight checks its attestation
  and its sum on the controller ([release-artifacts](release-artifacts.md)).
- `/usr/local/share/ratatoskr-web/releases/<commit>` holds it. Only root writes there. `current` and `previous` are
  links. The switch to another release is the change of `current`, and it needs no reload of nginx.
- `previous` keeps the parts that an open page of the release before still loads. An older release is removed.
- A release that an interrupted run left behind is unpacked again: a marker in `/var/lib/ratatoskr-deploy/web/` is
  written after its last file.
- To go back, pin the earlier commit and run the playbook. The bundle holds no state, and the current one becomes the
  previous one.

## The tunnel

- The playbook owns the block between `# BEGIN ratatoskr-web` and `# END ratatoskr-web` in
  `/etc/cloudflared/config.yml`, with one rule. The rest of the file belongs to the operator.
- It stops before a change when the file has no final rule `http_status:404`, or when another rule names the hostname or
  the port 8184. `cloudflared` takes the first rule that fits, so a second one would decide by its place.
- `cloudflared` checks the new file before it replaces the old one. The rule comes after nginx answered with the page
  of the pinned release.
- The DNS record of the hostname belongs to the operator:
  `cloudflared tunnel route dns <tunnel> <hostname>`.

Tests: `harness/crates/workspace-core/tests/web_client_hosting.rs`, the case `web_client` of
`deploy/ansible/molecule/default/verify.yml`, and the `reading-path` profile, which runs the same site file.
