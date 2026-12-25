# Durable local journal

The append-only file `archive-journal.jsonl` that holds the lifecycle of each archive across a crash.
The upload queue, the menu and the diagnostics read it.

## Entries

- The states are `discovered -> archived -> hashed -> queued -> uploading -> uploaded -> confirmed`. No
  state can be skipped.
- The journal appends and synchronizes each transition before a caller can see it. When an append fails, the
  journal removes the bytes that it already wrote, so that the next record starts on a line of its own.
- The idempotency key is `ratatoskr-export-agent/sha256/<digest>` in the first [round](#rounds), and the same
  with `/round-<n>` in a later one. It derives only from the SHA-256 digest and the round, and survives a
  restart. The journal holds one entry per digest and refuses a second one.
- Every entry holds its route (`chatgpt` or `claude`), the bounded classification evidence and the
  folder policy. A transition that alters the digest, the key or any of these three is refused.
- A queued or uploading entry also holds what a safe resume needs: the resumption token, the chunk
  size, the acknowledged chunk indices, the attempt and reopen counts, the next retry time, the control
  state and the failure reason.
- An entry with a Platform operation also holds the operation id, the last valid status with its
  observation time, and whether its terminal notice was delivered. An operation id never changes
  within a round.
- The journal never holds archive bytes, credentials, backend diagnostics or the original source path.
  It holds the path of the managed copy, which is never sent or shown.

## Rounds

- A round is one sending of the archive to Platform. Each entry starts in round 1, and an entry without a stored
  round is in round 1. The user starts the next one with [Send Again](durable-offline-upload-queue.md#send-again).
  The agent starts one by itself only after
  [an open for a stale operation](durable-offline-upload-queue.md#an-open-after-the-end).
- A new round keeps the id, the digest, the route and the managed copy. It adds 1 to the round, takes the key of
  that round, sets the state to `queued`, and drops the operation id, the last status and everything about the
  upload.
- The journal accepts a new round only after an import that ended as failed or cancelled, or after an upload that Platform
  refused because the import was cancelled. It accepts an automatic round only from an `uploading` entry with an
  operation. That round also stores how many automatic rounds came in a row. A replay checks the same rules. An entry whose key does not belong to
  its round is a safe stop.
- An older version that does not know a new round, an automatic round or the import status `cancelled`, stops safely on a journal
  that holds one.

## Recovery

- On launch, a valid journal is replayed into its last consistent state. An `uploading` entry becomes
  `queued` with the same key. Every other state stays as it is.
- Data that is malformed, truncated (no final newline), wrong by checksum, or impossible as a
  transition is a safe stop with a typed error. The agent does not change the journal, invent an entry
  or schedule an upload from it.
- A record without the per-entry route is refused in the same way. The managed archives stay
  unchanged.
- Only the running agent opens the journal, because opening writes the recovery. Diagnostics reads the
  open journal. When the agent could not start, Diagnostics replays the file in memory, shows an
  interrupted upload as `queued` and writes nothing.

## Compaction

- Above its bound (default 1,048,576 bytes), the journal becomes one snapshot of the live entries. The
  agent writes the snapshot to a temporary file in the same directory, synchronizes it and renames it
  over the journal.
- Reopening a compacted journal gives the same entries.
- A snapshot that is larger than the bound is not written, and the journal keeps growing.
