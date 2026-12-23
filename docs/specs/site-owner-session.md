# Site owner session

How the owner of a site gets a session that is valid only for that site, how the site presents it, and how the
owner sees and ends it. Platform issues and checks the session; the site SDK drives the sign-in.

## Sign-in codes

- `POST /v1/sites/{site}/sign-in-codes` issues a code only to a live browser session that no paired device opened
  and whose user holds `platform.owner`, and only for a site with an approved manifest. For any other site the
  answer is 404 `sites.site_not_found`.
- The code is bound to the site id, the owner, a PKCE S256 challenge, the return path and the approved hostname.
  The return path is a path on the site, at most 1024 bytes.
- It expires 60 seconds after issue and works once. Its first presentation consumes it, also when it is refused.
- Platform stores only the SHA-256 digest of the code. The answer names the reserved page
  `https://<hostname>/.ratatoskr/sign-in/` with the code.

## Redeeming a code

- `POST /v1/sites/{site}/sessions` is the only sign-in route. It accepts an anonymous request and authenticates it
  only by the code and the PKCE verifier. The `Origin` must be the approved hostname, and the public rate limit
  applies.
- Platform checks again that the approving session is live, that the owner still holds `platform.owner`, and that the
  site is still approved with the hostname that the code is bound to.
- A code that is unknown, expired, already used, bound to another site or presented with a wrong verifier always
  gets the same unauthenticated error, and no session is created.
- Success creates one session of the kind `site_owner` with the audience `site:<site id>` and sets the cookie
  `__Host-ratatoskr-site` with `HttpOnly`, `Secure`, `SameSite=Strict`, `Path=/` and no `Domain`.

Tests: `crates/identity/tests/site_sign_in.rs`, `crates/public-api/tests/site_sessions.rs` in
`ratatoskr-platform`.

## Where the session is valid

- It authenticates only in that cookie, and only on a `site-origin` route or the release route whose `{site}` is
  the site of its audience. Platform reads the cookie on no other route.
- Anywhere else it is no credential: another site treats the caller as anonymous, and a general route, a
  management route of its own site, or an `Authorization` header gives the unauthenticated error.
- It ends 12 hours after issue or 1 hour after its last use, whichever comes first. It has no refresh credential.
  A new sign-in creates a new session and never extends an old one.

Tests: `crates/identity/tests/site_owner_session.rs` in `ratatoskr-platform`.

## Unsafe methods

- Any method except `GET`, `HEAD` and `OPTIONS` needs the header `X-Ratatoskr-Site-Request: 1` and an `Origin`
  equal to `https://` and the approved hostname. Otherwise the answer is the forbidden error, and no command is
  published.
- Platform answers no CORS preflight under `/v1/sites/{site}/`: the response has no
  `Access-Control-Allow-Origin`.

## Seeing and ending sessions

- The session list of the owner shows each live `site_owner` session with its site id, approved hostname, issue
  time and last use. It never shows a token, a digest or a cookie value.
- The owner can revoke one session (`DELETE /v1/sessions/{session_id}`) or every session of one site
  (`POST /v1/sessions/revoke-site`). Sessions of other sites stay live.
- A withdrawal of the approval revokes every `site_owner` session of the site in the same transaction.

Tests: `crates/public-api/tests/sessions.rs`, `crates/public-api/tests/site_sessions.rs` in
`ratatoskr-platform`.
