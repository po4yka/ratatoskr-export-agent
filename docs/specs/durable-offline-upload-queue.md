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
  entry. The next one, the 25th, fails the entry with the reason `retries_exhausted`. A capacity
  deferral does not count, and an acknowledged chunk resets the count.
- A permanent failure (validation, policy, digest or authentication) stops automatic retry: the control
  state becomes `failed` and there is no next retry time. The preserved archive stays, the entry counts
  as needing attention ("1 upload need attention"), and no request follows until the user retries it.
- An upload that starts while the agent has no usable credential fails in the same way. After a new pairing,
  the user must retry it.

## How a Platform answer is classified

| Route | Answer | Result |
| --- | --- | --- |
| any | `401` | see [the pairing](#which-401-costs-the-pairing) |
| any | `403`, `413` | permanent |
| `prepare`, `open` | `400`, `409`, `422` | permanent |
| `prepare`, `open` | `404` | retryable |
| `status`, `chunk`, `finalize` | `404` | the session is gone |
| `chunk`, `finalize` | `400` | retryable |
| any | `408`, `429`, `5xx` | retryable, honours `Retry-After` |
| any | any other `4xx` | permanent |

For an answer in the last two rows, a valid error envelope decides: `retryable: true` makes it
retryable, and `retryable: false` makes it permanent. For example, `418` with `retryable: true` is
retried, and `503` with `retryable: false` is not. `Retry-After` counts only as a positive number of
whole seconds.

Examples of a permanent answer are `403` `chatgpt.account.unmapped` on `finalize`, and `413`
`payload_too_large` on `prepare` or on a chunk.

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
- `maxUploadBytesPerSecond` is the byte budget of one queue pass, shared by all uploads. A pass runs at
  each reconciliation of the runtime, not every second.
- An entry that gets no upload slot stays queued. When the byte budget is used up, the next chunk is
  neither read nor sent, and the entry waits for the next pass.

## User controls

- Pause, cancel and Retry Now act on one queued entry and change the durable state. The entry keeps its
  provider, its operation and its key, so a paused Claude archive does not affect a ChatGPT archive.
- Pause and cancel stop further requests. The preserved archive stays.
- Retry Now makes the entry eligible at once, with a fresh attempt and reopen budget and no failure
  reason.
- The menu row of a failed entry names the reason: "Upload failed (retries exhausted)" or "Upload failed
  (session expired)".
