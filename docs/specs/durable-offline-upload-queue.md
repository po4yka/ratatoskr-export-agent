# Offline upload queue

How the agent retries, limits and stops uploads of preserved archives. The user sees the result in the
status menu. The transfer itself is in
[resumable-archive-upload.md](resumable-archive-upload.md).

## Retries

- After a lost connection, an interruption, a timeout or a retryable answer, the entry goes back to
  `queued` in the journal before the failure is reported. The retry state survives a restart. It holds
  no archive bytes and no credentials.
- The delay starts at 5 seconds and doubles up to 3600 seconds. A later `Retry-After` wins. There is no
  jitter.
- No request starts before the stored retry time.
- `UploadRetryPolicy.maximumAttempts` (default 24) bounds the consecutive retryable failures of one
  entry. The next one, the 25th, fails the entry with the reason `retries_exhausted`. A stop
  by the agent itself (see [Limits](#limits)) does not count, and an acknowledged chunk resets the count.
- A permanent failure (validation, policy, digest or authentication) stops automatic retry: the control
  state becomes `failed` and there is no next retry time. The preserved archive stays, the entry counts
  as needing attention ("1 upload need attention"), and no request follows until the user retries it.
- An upload that starts while the agent has no usable credential fails in the same way. After a new pairing,
  the user must retry it.

## A journal write that fails

- When the journal refuses a write during an upload, for example on a full disk, the transfer stops. This is
  a retryable failure, not a permanent one.
- When the return to `queued` cannot be written either, the queue keeps the retry state in memory and writes
  it again at the start of each pass. The entry goes on after the first write that succeeds, without a
  relaunch. After a relaunch, the journal returns the entry to `queued` from its last checkpoint.
- Until then the menu title is "Upload state could not be saved", and the entry does not count as a running
  upload.

## How a Platform answer is classified

| Route | Answer | Result |
| --- | --- | --- |
| any | `401` | see [the pairing](#which-401-costs-the-pairing) |
| any | `403`, `413` | permanent |
| any | `409` `platform.ai_archive.cancelled` | the import is [cancelled](#an-import-that-was-cancelled) |
| `open` | `409` `platform.ai_archive.ended` | the operation [is over](#an-open-after-the-end) |
| `prepare`, `open` | `400`, `409`, `422` | permanent |
| `prepare`, `open` | `404` | retryable |
| `status`, `chunk`, `finalize` | `404` | the session is gone |
| `chunk`, `finalize` | `400` | retryable |
| `prepare`, `open` | `503` `platform.ai_archive.storage_full` | retryable, see [no room](#the-server-has-no-room) |
| any | `408`, `429`, `5xx` | retryable, honours `Retry-After` |
| any | any other `4xx` | permanent |

For an answer in the last three rows, a valid error envelope decides: `retryable: true` makes it
retryable, and `retryable: false` makes it permanent. For example, `418` with `retryable: true` is
retried, and `503` with `retryable: false` is not. `Retry-After` counts only as a positive number of
whole seconds.

Examples of a permanent answer are `403` `chatgpt.account.unmapped` on `finalize`, and `413`
`payload_too_large` on `prepare` or on a chunk.

`503` `platform.ai_archive.finalize_running` on `finalize` is an ordinary retryable answer. The next run
finds every chunk received, sends none of them again and asks `finalize` again. At the default delays, the
24 retries span more than 15 hours.

## The server has no room

- The code `platform.ai_archive.storage_full` means that the server has no room for this archive now. The entry
  stays in the queue with the usual delays and the usual bound of attempts.
- While it waits, the row of the archive says "Waiting: the server has no room for this archive". The text ends
  with the next successful `open` or with another kind of failure.
- When the attempts run out, the row says "Upload failed (the server has no room for this archive)". The user
  frees room on the server and chooses Retry Now.

## An import that was cancelled

- The user can cancel an import in another client while the agent still uploads. Platform then answers `409` with
  the code `platform.ai_archive.cancelled`.
- The upload ends at once with the reason `import_cancelled`, and no request follows. The row of the archive says
  "Import cancelled". The entry does not count as an upload that needs attention, and the queue goes on with the
  next one.
- The only action for the entry is [Send Again](#send-again). Retry Now would ask the cancelled operation again.

## An operation that ended

- When Platform says that the operation of an entry ended as `failed` or `cancelled`, only [Send Again](#send-again)
  goes on, wherever the agent learned it.
- After an upload fails for good, for any reason but a cancelled import, and the entry has an operation id, the queue
  asks `GET /v1/operations/{id}` once. The status of the answer to the upload is not enough, because a `4xx` can also
  come from an operation that still waits.
- `failed` or `cancelled` becomes the [import status](backend-import-status.md) of the entry, and its row says "Import
  failed" or "Import cancelled". Any other status, an invalid answer or no answer changes nothing: the row stays
  "Upload failed" with Retry Now.

## An open after the end

- Platform ends the session of an upload 24 hours after its last chunk, and then the operation as `failed` with the
  code `platform.operation.stale`. This happens when a Mac is off in the middle of an upload. The next `status` is
  `404`, and the `open` after it is `409` with the code `platform.ai_archive.ended`.
- The queue then asks `GET /v1/operations/{id}`:

| The operation | The entry |
| --- | --- |
| `succeeded`, `partially_succeeded` | becomes `uploaded` with that import status, because only the answer to `finalize` was lost |
| `failed`, and `platform.operation.stale` is the only error code | begins the next [round](durable-local-journal.md#rounds) by itself, and the next pass sends the archive from the first chunk |
| `failed` with any other code or with none, `cancelled` | waits for [Send Again](#send-again) |
| no answer, an invalid answer, or a status that is not an end | waits in the queue as after any retryable failure, and asks again at the next `open` |

- At most `maxSessionReopens` rounds in a row begin by themselves (default 3). After that, the row says "Import
  failed" and only Send Again goes on.
- A chunk that Platform stores in a round does not start this count again, because the next round begins at the first
  chunk. A session lives for at most 7 days, so an archive that needs longer would go out again and again without an
  end. Send Again and Retry Now start the count again.
- When the managed copy is gone, no round begins, and the entry waits for the user.
- A pause or a cancel that the user asked for meanwhile goes first.

## Which 401 costs the pairing

- Only a `401` whose body is an error envelope with the code `platform.auth.unauthenticated` rejects the
  device credential. After one refresh and a second such answer, the agent removes the credential and
  asks for a new pairing.
- Any other `401` means that Platform is unavailable. This includes a receiver's code such as
  `claude.auth.unauthenticated`, an empty body and a body that is not an envelope. It never removes the
  credential or changes the pairing status.

## Dead sessions

- After a `404` on `status`, `chunk` or `finalize`, the agent drops the resumption token and the
  acknowledged chunks. The next run opens a new session for the same operation and sends the chunks
  again.
- The new session has a new idempotency key: the journal key plus `/session-<n>`.
- An entry reopens at most `maxSessionReopens` times (default 3). The fourth `404` fails it with the
  reason `session_expired`.

## Limits

- At most `maxConcurrentUploads` uploads run at the same time.
- `maxUploadBytesPerSecond` is a rate over real time, and all uploads share it. The first chunk goes at
  once. A later chunk is read and sent only when the chunks before it are paid for at that rate. Time
  without an upload earns no credit, so there is no burst after a pause.
- A pass sends an archive to its end, whatever its size, and stores a checkpoint after every acknowledged
  chunk. At the default of 8 MiB a second, an archive of 10 GiB takes at least 21 minutes and 20 seconds.
- A large archive holds one upload slot until it ends. With the default of two slots, the other entries go
  through the second slot meanwhile, one after the other, and share the rate with the large archive. When
  every slot is taken, or `maxConcurrentUploads` is 1, the other entries stay `queued`, and the next one
  starts as soon as a slot gets free.
- A trigger during a long pass starts only entries that wait, in free slots. It never starts a second
  upload of a running entry. One pass tries an entry at most once.
- A retry delay counts from the failure, not from the start of the pass.

## Interruptions

- The agent stops every running upload when the Mac goes to sleep, when the network is lost, and when the
  user quits. It cancels the request on the wire or the wait for the rate at once.
- The network is lost when macOS reports the path as unsatisfied. A path that a new connection can bring
  up, for example a VPN on demand, is not lost, and the agent keeps trying on it.
- The entry goes back to `queued` with its checkpoint. This is not a failed attempt and has no delay.
- No upload starts until every reason has ended. After wake or the return of the network, the uploads go on
  from their checkpoints.

## User controls

- Pause and cancel act on one queued or running entry, Retry Now on one queued entry. They change the
  durable state. A running upload stops at once and keeps its checkpoint. When the receiver already took the
  whole archive, the control fails and the upload counts as finished.
- The entry keeps its provider, its operation and its key, so a paused Claude archive does not affect a
  ChatGPT archive.
- Pause and cancel stop further requests. The preserved archive stays.
- Retry Now makes the entry eligible at once, with a fresh attempt and reopen budget and no failure
  reason.
- "Uploads" offers Retry Now for a paused or failed entry, but not after a cancelled import
  or an operation that ended.
- The menu row of a failed entry names the reason: "Upload failed (retries exhausted)", "Upload failed
  (session expired)" or "Upload failed (the server has no room for this archive)".

## Send Again

- Send Again starts a new [round](durable-local-journal.md#rounds) of the same archive, with a new idempotency key
  and so a new operation. Without a new key, Platform would give the ended operation back.
- It is offered for an operation that [ended](#an-operation-that-ended) as `failed` or `cancelled`, before or after the
  end of the upload, and for an upload that ended because the import was cancelled. A running import, an import with a result and an import with an unverified result do not have it.
- Only the user starts it. The agent sends an archive again by itself in one case: after
  [an open for a stale operation](#an-open-after-the-end), because nobody imported that archive.
- The archive waits as `queued` with a fresh attempt and reopen budget, and the next pass sends it. Every repeat of a
  request within the round has the key of the round. A session that replaces a dead one adds `/session-<n>` to it.
- When the managed copy is gone, nothing changes and the user sees "This archive cannot be sent again. The copy that
  the agent kept of it is gone."
