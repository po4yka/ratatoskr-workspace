#!/usr/bin/python3
# Compares the schema of each service in the live database with the one that its pinned schema.sql
# makes in an empty database. There are no migrations (AGENTS.md, Development status), and a service
# does not alter a table that is there. It would start on the old one and fail at its first query.
#
# PostgreSQL makes both texts with pg_dump, so a changed constraint, index or function shows too, and
# a changed comment does not. The scratch database is dropped again, so this reports no change.

DOCUMENTATION = r"""
module: ratatoskr_schema
short_description: Refuse a database whose schema differs from the pinned schema.sql files
options:
  schemas: {required: true, type: dict, description: The text of schema.sql for each repository.}
  container: {default: shared-postgres, type: str}
  compose: {required: true, type: path, description: The compose file that starts the container.}
  data: {required: true, type: path, description: The data directory of the cluster on the host.}
  database: {default: ratatoskr, type: str}
"""

import difflib
import os

from ansible.module_utils.basic import AnsibleModule

SCRATCH = "ratatoskr_schema_check"
NAMESPACES = "select nspname from pg_namespace where nspname !~ '^pg_' and nspname not in ('information_schema', 'public')"
SHOWN = 6


class Cluster:
    def __init__(self, module):
        self.module = module
        self.container = module.params["container"]

    def run(self, *argv, stdin=None):
        return self.module.run_command(
            ["docker", "exec", "-i", self.container, *argv], data=stdin, binary_data=True
        )

    def psql(self, database, sql, what):
        rc, out, err = self.run(
            "psql", "-U", "postgres", "-d", database, "-v", "ON_ERROR_STOP=1", "-qXAt", stdin=sql.encode()
        )
        if rc != 0:
            self.module.fail_json(msg=f"{what} failed (exit {rc}): {err.strip()}")
        return out.split()

    def definition(self, database, namespaces):
        selected = [f"--schema={name}" for name in namespaces]
        rc, out, err = self.run(
            "pg_dump", "-U", "postgres", "-d", database, "--schema-only", "--no-owner", "--no-privileges",
            "--no-comments", *selected
        )
        if rc != 0:
            self.module.fail_json(msg=f"pg_dump of {database} failed (exit {rc}): {err.strip()}")
        # \restrict carries a random word in every dump.
        noise = ("--", "\\restrict", "\\unrestrict")
        return [line for line in out.splitlines() if line.strip() and not line.lstrip().startswith(noise)]

    def drop_scratch(self):
        self.psql("postgres", f"set client_min_messages = error; drop database if exists {SCRATCH} with (force)",
                  "the removal of the scratch database")


def differences(cluster, database, schemas):
    live = set(cluster.psql(database, NAMESPACES, "the look at the live schemas"))
    seen = set()
    found = {}
    for repository in sorted(schemas):
        cluster.psql(SCRATCH, schemas[repository], f"schema.sql of {repository} in an empty database")
        pinned = set(cluster.psql(SCRATCH, NAMESPACES, "the look at the pinned schemas"))
        own, seen = sorted(pinned - seen), pinned
        if not live.intersection(own):
            continue  # The service was never started here, and its first start makes the schema.
        before = cluster.definition(database, own)
        after = cluster.definition(SCRATCH, own)
        changed = [line for line in difflib.unified_diff(before, after, lineterm="", n=0)
                   if not line.startswith(("---", "+++", "@@"))]
        if changed:
            found[repository] = changed
    return found


def main():
    module = AnsibleModule(
        argument_spec=dict(
            schemas=dict(type="dict", required=True),
            container=dict(type="str", default="shared-postgres"),
            compose=dict(type="path", required=True),
            data=dict(type="path", required=True),
            database=dict(type="str", default="ratatoskr"),
        ),
        supports_check_mode=True,
    )
    p = module.params
    if not os.path.exists(os.path.join(p["data"], "PG_VERSION")):
        module.exit_json(changed=False, compared=False)
    cluster = Cluster(module)
    if cluster.run("pg_isready", "-q", "-U", "postgres")[0] != 0:
        module.fail_json(msg=f"the schemas cannot be compared, because {p['container']} does not answer; "
                             f"start it with `docker compose -f {p['compose']} up -d`")
    if p["database"] not in cluster.psql("postgres", "select datname from pg_database", "the list of databases"):
        module.exit_json(changed=False, compared=False)

    cluster.drop_scratch()
    cluster.psql("postgres", f"create database {SCRATCH} template template0", "the scratch database")
    try:
        found = differences(cluster, p["database"], p["schemas"])
    finally:
        cluster.drop_scratch()
    if found:
        parts = []
        for repository, lines in found.items():
            more = f" and {len(lines) - SHOWN} more lines" if len(lines) > SHOWN else ""
            parts.append(f"{repository}: {' | '.join(lines[:SHOWN])}{more}")
        module.fail_json(
            msg="the database has another schema than this commit (- is the database, + is the commit). "
                + "; ".join(parts)
                + ". Nothing was changed. Make the database new (docs/FIRST_DEPLOYMENT.md, section 12), "
                "or check out the commit that was deployed.",
            differs=sorted(found),
        )
    module.exit_json(changed=False, compared=True)


if __name__ == "__main__":
    main()
