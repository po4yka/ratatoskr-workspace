# Delete, analyse again and bring back a library item

## Goal

The user deletes an item of the library in the web client or in the bot, has an item analysed again, and brings a
deleted source back. The code of each service is on its `main`, or in review. This plan covers what is left in this
repository: the shared rules, a run with the real services together, the changeset and the pins.

## Decisions

- **One spec for the rules between services:** `docs/specs/library-item-lifecycle.md`. The rules of one service stay in
  its own `docs/specs`. The new spec names them and does not repeat them.
- **A new native flow F9** and not legs in F1, F5, F7 and F8. The return asks all services that can have a source, so
  the flow needs all seven of them at once. No flow has that today, and no flow runs Notes.
- **F9 has no browser worker.** So the check for Chromium looks at the binaries of a flow and no longer at its site.
- **The functions of F8 about captures and feeds move to `lib/reader.sh`,** because F9 needs the same ones.
- **One raise of all pins,** after the web client and the bot. An older Platform refuses nothing, but it has no routes,
  so a half raise shows buttons that end with `404`.
- **Each database is created again once.** The schemas of Platform, Knowledge, Extractor and Telegram change in place.
  The playbook stops before a change when the live schema differs.

## Steps

1. Write F9 and run it against the merged commits. A defect of a service goes to its repository.
2. Write the spec, and correct `analysis-read.md` and `source-library-read.md`.
3. Add the legs of the bot when its two changes are on `main`.
4. Raise the pins, run every flow, the browser profile and the snapshot checks, and write the changeset.

## Check

`integration/native/run.sh f9` passes on the raised pins, together with F0 to F8, and the gate of `DEVELOPMENT.md`.
