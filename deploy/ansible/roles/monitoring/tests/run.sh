#!/usr/bin/env bash
# The unit tests of the alert rules and of the messages, with the versions that the host runs. Needs Docker and
# the submodule of Platform.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
tests=deploy/ansible/roles/monitoring/tests
image() { sed -n "s/^ratatoskr_$1_image: \"\(.*\)\"\$/\1/p" "$root/deploy/ansible/group_vars/all/host.yml"; }

docker run --rm --network none --volume "$root:/workspace:ro" --workdir "/workspace/$tests" "$(image vmalert_tool)" \
    unittest --files=host-alerts.test.yml --files=bus-alerts.test.yml --disableAlertgroupLabel

python3 "$root/$tests/messages.test.py" "$(image alertmanager)"
