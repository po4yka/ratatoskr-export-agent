# Immutable local archive store

The folder `archives` in the agent's support directory, where the agent keeps the exact bytes of each
accepted export. Nothing outside the agent reads it.

## Layout and copy

- The path is `<provider>/<year>/<month>/<sha256>` with `.zip`, `.json` or `.bin`. The provider comes
  from the classification, and the month is the month of the archival.
- The agent hashes the bytes while it copies them, and checks the size of the copy before it publishes.
  The original file is never changed or moved.
- A source that vanishes or shrinks during the copy fails the archival, and nothing is published.

## Atomic publication

- Each copy goes to a temporary file (`.ratatoskr-tmp-*`) in the destination folder. One rename gives it
  the final name.
- A final path is never partial. An interrupted archival leaves no entry, and a later run for the same
  content completes normally.
- A failed archival removes its temporary file. A temporary file that a crash left behind is removed by
  a later archival into that folder, when it is more than one hour old.

## Write once

- When the final path already holds the same digest, the agent returns the existing entry
  (`reusedExistingEntry`). It does not rewrite, truncate or re-timestamp the file, and it leaves no
  temporary file.
- When the final path holds other bytes, the archival fails with `occupiedDigestMismatch`, and the
  existing file stays as it is. The agent never overwrites content.
- The check covers only that path. The same content archived in another month is copied again.

## Disk budget

- `maxArchiveStoreBytes` bounds the total bytes of the store. When the stored bytes plus the incoming
  size exceed it, the archival fails with `overBudget`, which names the limit, before any copy starts. No
  file or temporary file appears.
- The budget check comes before the duplicate check, so a full store also refuses known content.
