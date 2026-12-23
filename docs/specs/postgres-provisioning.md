# PostgreSQL provisioning

The one database of the fleet, the role of each service, and the files that create them. Every service repository
with a database takes part, and [host-provisioning](host-provisioning.md) runs the files.

## One database, one role for each service

- The database is `ratatoskr`. `deploy/postgres/01-database-and-roles.sql` in `ratatoskr-platform` creates it with
  an explicit ICU collation.
- Every service connects as its own role, and every schema is namespaced by its service.
- Platform's roles are `ratatoskr_edge`, `ratatoskr_ingest` and `ratatoskr_scheduler`. The other roles are
  `ratatoskr_<service>` for `chatgpt`, `claude`, `knowledge`, `channel_digests`, `telegram` (the webhook and the
  dispatcher share it), `x`, `instagram`, `threads`, `vault`, `github`, `extractor`, `notes` and `sites`.
- The database URL of every `deploy/systemd/*.conf.example` is
  `postgres://ratatoskr_<service>:CHANGE-ME@127.0.0.1:5432/ratatoskr`. `ratatoskr-extractor` spells it with
  `postgresql://` and `REPLACE_ME`.
- A URL with another host, port or database, or with a role that no checked-in file creates, fails the check, which
  names the repository, the example and the fault.
- The development compose files keep their own databases, as each README says.

## The role files

Each of those service repositories ships `deploy/postgres/role.sql`, which:

- creates the role when it is absent, without a password; `\password` sets the password separately;
- applies `nosuperuser nocreatedb nocreaterole noreplication nobypassrls`;
- grants `connect` and `create` on the database to the role;
- connects to `ratatoskr` and revokes all rights on schema `public` from the role.

Knowledge's file differs. It also runs `create extension if not exists vector`, because pgvector is not a trusted
extension and only an administrator can install it. It grants `usage` on schema `public`, where the `vector` type
lives. Its README, its `deploy/README.md` and its example state this prerequisite.

A role file that does not run as written is a defect of its repository. Whoever provisions does not patch it.

## Order

`01-database-and-roles.sql`, the first start of Edge (it applies `schema.sql`), `02-grants.sql`, and then the
`role.sql` of each service before its first start. `deploy/README.md` in `ratatoskr-platform` gives this order. Run
on a fresh cluster, every role connects, is not a superuser and has none of the other privileges.

Tests: `harness/crates/workspace-core/tests/postgres_roles.rs`, `integration/native/flows/f0-topology.sh`.
