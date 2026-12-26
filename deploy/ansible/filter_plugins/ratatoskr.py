# ratatoskr_lock reads workspace.lock, the generated snapshot of the pinned commits, for the
# controller-side preflight. tomllib is in the standard library from Python 3.11, which the
# controller needs. ratatoskr_waiting says which services wait for the operator, and ratatoskr_probes
# where the readiness of the others is asked. ratatoskr_waiting_requests reads the monitoring of NATS.

import tomllib


def ratatoskr_lock(text):
    """workspace.lock text -> {repository id: {path, commit, remote, slug}}."""
    lock = tomllib.loads(text)
    pinned = {}
    for repository in lock.get("repositories", []):
        remote = repository["remote"]
        slug = remote.removeprefix("https://github.com/").removesuffix(".git")
        pinned[repository["id"]] = {
            "path": repository["path"],
            "commit": repository["commit"],
            "remote": remote,
            "slug": slug,
        }
    return pinned


def ratatoskr_waiting(services, files):
    """What each service of services.json still waits for, given the files that the host has.

    `services` maps a name to the missing entries of its `waits_for`. `unconfigured` lists the names
    whose configuration cannot be written: a value is missing, or a file that a setting reads.
    """
    waiting = {}
    unconfigured = []
    for service in services:
        missing = [
            entry
            for entry in service.get("waits_for", [])
            if (entry["file"] not in files if "file" in entry else not entry["value"])
        ]
        if not missing:
            continue
        waiting[service["name"]] = [entry["what"] for entry in missing]
        settings = [str(value) for value in service["settings"].values()]
        if any(
            "file" not in entry or any("{file:%s}" % entry["file"] in value for value in settings)
            for entry in missing
        ):
            unconfigured.append(service["name"])
    return {"services": waiting, "unconfigured": unconfigured}


def ratatoskr_probes(services, waiting):
    """Name, port and path of the readiness check of each service that waits for nothing.

    The browser worker has no operator listener, so nothing can ask it.
    """
    return [
        {
            "name": service["name"],
            "port": service["operator_port"],
            "path": service.get("ready_path", "/health/ready"),
        }
        for service in services
        if service["name"] not in waiting and "operator_port" in service
    ]


def ratatoskr_waiting_requests(jetstream, consumer):
    """How many requests for work the durable `consumer` has, in the answer of /jsz of NATS."""
    return sum(
        detail.get("num_waiting", 0)
        for account in jetstream.get("account_details") or []
        for stream in account.get("stream_detail") or []
        for detail in stream.get("consumer_detail") or []
        if detail["name"] == consumer
    )


class FilterModule:
    def filters(self):
        return {
            "ratatoskr_lock": ratatoskr_lock,
            "ratatoskr_probes": ratatoskr_probes,
            "ratatoskr_waiting": ratatoskr_waiting,
            "ratatoskr_waiting_requests": ratatoskr_waiting_requests,
        }
