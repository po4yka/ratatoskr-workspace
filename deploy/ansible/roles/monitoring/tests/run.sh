#!/usr/bin/env bash
# The unit tests of the alert rules, with the version of vmalert that the host runs. Needs Docker and
# the submodule of Platform.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
tests=deploy/ansible/roles/monitoring/tests
image="$(sed -n 's/^ratatoskr_vmalert_tool_image: "\(.*\)"$/\1/p' "$root/deploy/ansible/group_vars/all/host.yml")"

docker run --rm --network none --volume "$root:/workspace:ro" --workdir "/workspace/$tests" "$image" \
    unittest --files=host-alerts.test.yml --files=bus-alerts.test.yml --disableAlertgroupLabel
