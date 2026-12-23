# Fleet smoke: failing runs without the fixes

## Goal

Show that each leg of the native smoke that tests a fleet fix really fails without that fix. The fixes are on `main`, and the legs
pass with them. The legs below were never run against the commit before their fix, so none of them is proven to detect the defect.

## Decisions

- Use the native smoke `integration/native/run.sh`, because the defects appear only between real services. It is a manual run on one
  machine and not a CI gate.
- A leg must fail for the reason that its fix removed. A run that stops at a missing route or key of an older commit proves
  nothing, and is recorded as such.
- The owner may accept the gap instead of the runs. Then this file is deleted and the changeset says so.

## Open steps

1. Run the legs of the first group. Use the named old commit for the listed repository, and the pinned commit for every other one:

   | Leg | Old commit |
   |---|---|
   | staging reaper | platform `1624d03` |
   | the same PDF twice | extractor `b44ba81` and knowledge `4bf28dd` |
   | conversation of 2 MiB, and credential outage | knowledge `4bf28dd` |
   | progress stream | telegram `04c25a5` |
   | resend, acknowledgement and stream erasure | chatgpt `78b3dfa` |
   | Claude deletion plan after a mapping change | claude `6f27d83` |

2. Run flow F4 (manifest retention) and flow F6 (deletion of a fact in flight) with channel-digests `65a5df7`, chatgpt
   `6e95087`, claude `272b683`, knowledge `577ccc3` and platform `3275d52`.
3. Record the result of each leg in `changesets/XR-021-fleet-cross-repo-fixes.yaml`, in the evidence of its fix.

`RATATOSKR_SMOKE_REF` sets one ref for every repository of a flow. These runs need a commit per repository, for example through a separate
clone of this workspace with other submodule commits. The baseline under `repos/` stays untouched.

## Check

For each leg the changeset names the old commit, the assertion that failed and the pass on the current commit.
