# ratatoskr_lock reads workspace.lock, the generated snapshot of the pinned commits, for the
# controller-side preflight. tomllib is in the standard library from Python 3.11, which the
# controller needs. ratatoskr_waiting says which services wait for the operator.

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


class FilterModule:
    def filters(self):
        return {"ratatoskr_lock": ratatoskr_lock, "ratatoskr_waiting": ratatoskr_waiting}
