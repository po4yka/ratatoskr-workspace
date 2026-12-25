# Web operational integration

How `ratatoskr-web` uses the [operational](operational-inspection-api.md) and [status](public-status-api.md)
routes of Platform, and the composed profile that proves it.

## Contract

- Web generates its API types from the pinned Platform OpenAPI document and commits them. When the document or
  the generated TypeScript differs from the committed digest, the contract check fails before the typecheck and
  the browser tests.
- Every request goes through the existing Edge gateway of Web to a generated public route. Web defines no wire
  shape of its own, uses no cast that hides a mismatch, and never reaches a database, an operator listener or a
  private service endpoint.

## Public status page

- `/status` renders without session boot and without capability discovery, and it does not redirect to login.
- It shows loading, operational, degraded, unavailable, stale and transport failure, each with text and not only
  with a visual mark. It names the overall state and each affected component.
- When the request loses transport, the page says that the current status cannot be reached. It never shows an
  empty or operational state then.

## Operational pages

- The routes are `/ops`, `/ops/schedules` and `/ops/audit`. The navigation and the routes follow the three
  operational capabilities.
- An absent capability gives an explained absence, also on a deep link, and no operational data. A failed
  capability read stays a retryable discovery failure.
- When the grant was revoked after the link was drawn, the page shows Platform's forbidden answer.
- The inspector shows every lifecycle state of the contract as itself. A failed and a partially succeeded
  operation look different, and neither looks like success. It shows user-safe failure codes and no private
  diagnostic.
- Schedules and audit events are paged with the server cursor, not filtered from an unbounded client list.
- Loading, empty, partial, stale, forbidden, offline and terminal failure are different states. An empty audit
  page is not a failed read.

Tests: `e2e/operational-views.spec.ts`, `e2e/public-status.spec.ts` in `ratatoskr-web`.

## Accessibility

It covers the status page, the operational routes and the application shell.

- They have semantic landmarks, a skip link that works, visible focus, correct focus after a route change or an
  error state, and text alternatives for non-text controls.
- Every control works with Tab, Shift+Tab, Enter, Space and Escape, in a logical order, and focus is not lost on
  navigation or disclosure.
- No state is carried by color alone. Contrast is AA in both themes, and reduced motion is respected.
- The automated audit scans the status and operational routes in the light and the dark theme and accepts no
  serious or critical violation.
- `docs/ACCESSIBILITY_CHECKLIST.md` in `ratatoskr-web` names every audited route, the method, the findings, the
  fixes and each manual check that is still open.

Tests: `e2e/accessibility.spec.ts`, `e2e/keyboard-navigation.spec.ts` in `ratatoskr-web`.

## Composed profile

- `integration/run-web-operational.sh` starts the Web production build, Edge, PostgreSQL and NATS. The names of
  the project, ports, databases, streams and volumes carry the task namespace.
- It uses synthetic users and credentials only. One user has `platform.owner` and one has not. Apart from
  deterministic seeding, it uses public HTTP routes and no private schema.
- It proves that an anonymous browser reads `/status`, the member is refused, the owner reads operations,
  schedules and audit history, and the production build serves every route.
- In the browser the owner signs in with a seeded one-time code, and the credential is only in the `HttpOnly`
  cookie. Edge is configured with the web origin `http://localhost`, and the browser of the test sends that name
  to the port that Docker chose. The HTTP checks beside the browser use bearer sessions.
- When its NATS stops after a healthy observation, the public status becomes degraded or unavailable, and the
  Web page shows that.
- Teardown removes only the resources of its own namespace.

Tests: `integration/tests/web_operational_profile_test.sh`, `integration/tests/web_operational_smoke.mjs`.
