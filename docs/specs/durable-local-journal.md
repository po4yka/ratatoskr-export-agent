# Durable local journal

The append-only file `archive-journal.jsonl` that holds the lifecycle of each archive across a crash.
The upload queue, the menu and the diagnostics read it.

## Entries

- The states are `discovered -> archived -> hashed -> queued -> uploading -> uploaded -> confirmed`. No
  state can be skipped.
- The journal appends and synchronizes each transition before a caller can see it. When an append fails, the
  journal removes the bytes that it already wrote, so that the next record starts on a line of its own.
- The idempotency key is `ratatoskr-export-agent/sha256/<digest>`. It derives only from the SHA-256
  digest and survives a restart. The journal holds one entry per digest and refuses a second one.
- Every entry holds its route (`chatgpt` or `claude`), the bounded classification evidence and the
  folder policy. A transition that alters the digest, the key or any of these three is refused.
- A queued or uploading entry also holds what a safe resume needs: the resumption token, the chunk
  size, the acknowledged chunk indices, the attempt and reopen counts, the next retry time, the control
  state and the failure reason.
- An entry with a Platform operation also holds the operation id, the last valid status with its
  observation time, and whether its terminal notice was delivered. An operation id never changes.
- The journal never holds archive bytes, credentials, backend diagnostics or the original source path.
  It holds the path of the managed copy, which is never sent or shown.

## Recovery

- On launch, a valid journal is replayed into its last consistent state. An `uploading` entry becomes
  `queued` with the same key. Every other state stays as it is.
- Data that is malformed, truncated (no final newline), wrong by checksum, or impossible as a
  transition is a safe stop with a typed error. The agent does not change the journal, invent an entry
  or schedule an upload from it.
- A record without the per-entry route is refused in the same way. The managed archives stay
  unchanged.
- Known defect: Diagnostics opens the same file a second time and runs this recovery too. During an upload it
  writes the entry back to `queued`, the next record of the running upload is then an impossible transition,
  and the next launch ends in a safe stop.

## Compaction

- Above its bound (default 1,048,576 bytes), the journal becomes one snapshot of the live entries. The
  agent writes the snapshot to a temporary file in the same directory, synchronizes it and renames it
  over the journal.
- Reopening a compacted journal gives the same entries.
- A snapshot that is larger than the bound is not written, and the journal keeps growing.
