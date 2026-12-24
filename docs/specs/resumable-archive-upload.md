# Resumable archive upload

How the agent sends one preserved archive to Platform. It uses the shared digest-first receipt protocol
(`docs/specs/blob-references.md` of `ratatoskr-workspace`). Retries and limits are in
[durable-offline-upload-queue.md](durable-offline-upload-queue.md).

## Order of an upload

1. `prepare` creates one import operation for one provider (`POST /v1/ai-archives/<provider>`). The agent
   stores the operation id in the journal before it opens a session. A later run uses the same operation.
2. `open` declares the byte size, the SHA-256 digest, the media type (`application/zip`) and the chunk size
   under the idempotency key of the journal entry. No archive byte goes out before the session is open.
3. `status` gives the chunk indices that the receiver has. The agent asks before it sends the first chunk
   of every run, so also after an interruption.
4. `chunk` sends each missing index with its exact length: the chunk size, or less for the last one.
5. `finalize` closes the same operation.

The agent stores the session token before it reports progress, and each acknowledged chunk when it is
acknowledged. It reads one chunk at a time from the preserved copy, never the whole archive.

## Resume

- After an interruption or a relaunch, the agent asks for the status of the stored token and sends only the
  indices that are missing there. The progress counts the acknowledged indices.
- An index that is outside the archive is a permanent failure.
- The agent reads each chunk at its own offset, the index times the chunk size of the session. So a chunk has
  the same bytes in the first pass and in any later one, whatever the receiver already has.
- A file that became shorter gives a chunk without its full length. That is a permanent failure, and the
  agent neither sends the chunk nor calls `finalize`. When the receiver already has every chunk, the agent
  does not read the file again.
- The agent does not hash the file again before a resume. A file that changed at the same length is sent as
  it is, and the final check of the digest refuses it.

## Completion

- The upload is complete only when the receiver answers `stored` with the byte count and the SHA-256 of the
  local fingerprint.
- `finalize` carries only the session token. The digest is the one that `open` declared, from the journal
  entry, and a resume neither computes nor sends another one.
- A mismatch, a conflict, or a validation or policy refusal is a permanent failure. The archive and its
  journal entry stay, and the upload is never shown as successful.
- The idempotency key derives from the digest. When the answer to `finalize` is lost, the next run finds
  every chunk received and finalizes the same session again. The receiver holds one receipt, and there is
  no second import.

## Evidence

The tests check the encodings against committed fixtures and local harnesses and need no live endpoint. They
do not prove a live integration, which is still pending.

Tests: `Tests/AgentCoreTests/BlobTransferFixtureTests.swift`,
`Tests/AgentCoreTests/ResumableUploadTests.swift`,
`Tests/AgentCoreTests/ResumedUploadBytesTests.swift`.
