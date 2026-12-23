# Platform device pairing

How the agent gets and keeps the right to talk to one Ratatoskr Platform origin. The user pairs it in
Settings with a one-time code from an authenticated primary session.

## Pairing

- The agent sends the code once, to `POST /v1/devices/pair` with the kind `export_agent`. The origin must be
  HTTPS without credentials, path, query or fragment. Redirects are not followed.
- A successful answer binds the agent to that origin and to a non-secret device id, and the status shows
  the host, a short device id and the credential expiry.
- Provider credentials, browser sessions, cookies and the device name never count as approval.
- When Platform refuses the code, the agent reports that pairing failed. It stores no partial identity and
  no credential, and authenticated work stays unavailable.
- When `backendBaseURL` is configured and differs from the paired origin, the runtime does not start.

## Where credentials live

- The device root secret, the access credential and the refresh token live only in one macOS Keychain
  record for the origin and the device. The record does not synchronize and does not leave this Mac.
- `paired-device.json` holds only the origin, the device and user ids and the credential expiry.
- Credentials and pairing codes never appear in configuration, the journal, logs, errors, diagnostics,
  URLs or visible status.
- When the Keychain record cannot be written or read, the agent reports that credentials are unavailable,
  stores them nowhere else and starts no authenticated work.
- After a relaunch, the agent restores the identity from the file and the credentials from the Keychain.

## Session rotation

- Every authenticated request (prepare, transfer, status, finalize, operation poll and the notes routes)
  gets its credential from the one session coordinator.
- One refresh runs at a time. A successful refresh replaces the access credential and the refresh token
  together before either is used. A replaced refresh token is never sent again.
- When Platform refuses the refresh, the agent tries once to open a new session with the device root
  secret. A success replaces both credentials, and the waiting request goes on without a new pairing.

## Lost authorization

- When Platform refuses both the refresh and the new session, the agent removes the credentials and shows
  "Pairing required". It also does this when Platform refuses a refreshed credential on a request.
- In that state, no authenticated request goes out and nothing retries the authentication. The archives,
  the journal, the queue and the non-secret identity stay. No upload is reported as complete.
- Which `401` counts as a refusal is in
  [durable-offline-upload-queue.md](durable-offline-upload-queue.md#which-401-costs-the-pairing).
- Unpair removes the Keychain record and the identity on this Mac. It sends nothing to Platform, so the
  device must also be revoked there.
