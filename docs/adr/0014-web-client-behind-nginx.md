# ADR-0014: nginx on the host serves the web client and forwards the API

> Status: Accepted  
> Date: 2026-12-25

## Context

The web client is a static bundle that calls `/v1` on the origin it came from. The session of the owner
is an `HttpOnly` cookie of that origin, and a passkey belongs to its hostname. No repository served the
bundle: Platform has no static route, and the port table had no port for it.
`cloudflared` is the only public path to the host, and it ends TLS.

## Decision drivers

- The pages and the API need one origin. Two origins would need CORS, and a cookie that travels between
  sites.
- The page that asks for consent to a site sign-in must not be framed, so each page needs its headers.
- A page that is open during a deployment still asks for parts of the release before.
- An upload has up to 16 MiB in one request, and an event stream is open for minutes.
- What decides the routes must be in this repository, where a test can run it.

## Considered options

1. **nginx on the host, in front of the bundle and of Edge.** One more process, from the packages of
   Debian.
2. **Rules with a `path` in `cloudflared`,** with `/v1/*` to Edge and the rest to a file server. The
   file server is still needed. The routes then exist only in the tunnel: a test or an operator on
   Tailscale does not have the same origin.
3. **A static route in Edge.** The process that holds the sessions would serve files too, and each change
   of a page would restart it.
4. **Cloudflare Pages.** The pages would leave the host, and the API would need a second hostname or a
   Worker in front of it.

## Decision

Option 1, as the owner chose on 2026-12-24. nginx listens on `127.0.0.1:8184` alone. The tunnel sends one
hostname to it. It answers `/v1/` from Edge and everything else from the bundle.
[`web-client-hosting`](../specs/web-client-hosting.md) says how.

- The bundle is the attested artifact of the commit that `workspace.lock` pins, as for each service. The
  repository of the client builds it in its own workflow, because the reusable workflow builds binaries.
- The security headers come from a file that the repository of the client ships, because only its build
  knows what the pages load.
- nginx sets no limit and no answer of its own for `/v1/`. Edge owns them, so a route has one behaviour
  with and without nginx.
- The owner adds the route of the hostname in the Cloudflare dashboard ([ADR-0015](0015-the-host-as-it-is.md)).

## Consequences

- nginx is a process that all browser traffic needs. Bots, devices and ingest webhooks do not use it.
- The existing hostname of the API keeps its own rule to Edge. Mobile and the extension can use either.
- An answer that Edge or a service gives before it read the whole body can get lost behind a proxy: the
  server closes a socket with unread bytes, and the reset overtakes the answer. In a measurement on
  loopback with bodies of 16 MiB, nginx lost 26 of 40 such answers, and a reverse proxy of the Go
  standard library, whose HTTP client `cloudflared` uses too, lost 36 of 60. The cause is the server and
  not the proxy, so the repair is in Edge: it reads the rest of the body first. The playbook is run on
  the host only with an Edge that has this repair.
- With `proxy_request_buffering on` nginx would hide a part of that defect. It would also write each
  chunk to the disk first and hide the progress of an upload, so it stays off.

## Security and privacy

- nginx listens on loopback, writes no access log and logs only critical errors, because an address holds
  the identifiers of what the owner reads.
- Only root writes the bundle, and the master process of nginx has no key and no secret to read.
- The Content Security Policy allows only scripts of this origin and no inline script. Several features of
  Cloudflare add a script to a page, and some are on by default. Each page therefore carries
  `Cache-Control: no-transform`, which
  [forbids them to change it](https://developers.cloudflare.com/rules/configuration-rules/response-body-inspection/).

## Compatibility and migration

Additive. The playbook now needs `ratatoskr_web_hostname`. A later change of that hostname ends all browser
sessions and makes the passkeys useless, because both belong to it. The owner then signs in with a code
from the bot and creates new passkeys.

## Validation

- `web_client_hosting.rs` in the harness compares the files with the port table, with Edge's deploy
  example and with the pinned client.
- The Molecule case `web_client` checks the running nginx on arm64.
- The `reading-path` profile runs the same site file in front of the real Edge.

## Follow-up

- App links of Android and universal links of iOS need two files under `/.well-known/` of this hostname.
  nginx answers 404 there until a release of Mobile needs them.
