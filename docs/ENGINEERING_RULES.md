# Export Agent engineering rules

> Last reviewed: 2026-12-23

This file holds the detailed rules that `AGENTS.md` points to. `ARCHITECTURE.md` describes the
components, `THREAT_MODEL.md` the controls and `TESTING.md` the suites. Where a rule names a feature
that does not exist yet, it applies from the day the feature is built.

## Files and local archive

### Folder access

- Use security-scoped bookmarks for the folders that the user selects.
- Write state and copied files atomically where the filesystem permits it.
- Keep the user's originals distinct from the copies that the agent manages.
- A cleanup never touches an unrelated file.

### Completed downloads

Before the agent hashes or uploads a file:

- ignore the known suffixes of a partial download, and handle a rename from a temporary name;
- require a stable size and modification time over a bounded quiet period;
- check that the file is readable and, where the platform permits, not exclusively locked;
- reject directories, devices, links and other special files;
- apply the configured size limit;
- record the discovery and the stability evidence.

Repeated events for one file are idempotent.

### Provider detection

The evidence may be a filename hint, the top-level names of the archive, a small probe of a manifest or
schema inside the archive safety limits, or a choice of the user.

- Detection is advisory routing. The backend parser decides the schema and the completeness.
- An ambiguous candidate needs a choice of the user or a generic backend intake.
- Record the detection method and the confidence.
- Keep a candidate of an unknown provider, and do not route a destructive action from a guess.

### Preservation

- Copy the source through a temporary destination, verify the size and the hash, and then publish it
  with a rename.
- Name the managed file by its content hash or a stable generated ID. Keep the provider filename only
  as sanitized display data.
- Keep the creation or download time as metadata where it is useful.
- A cleanup policy is opt-in, asks for confirmation and leaves at least one verified local copy.

## Journal and upload

### Journal

`JournalEntry` in `Sources/AgentCore/JournalModel.swift` is the current record. The journal has to hold
the local ID, the provider hint, the original and managed paths, size and hash, the time of each step,
the upload idempotency key, the operation ID, the attempt state with its failure class, the backend
import and completeness references, and the reminder state.

- Do not upload identical content again without an explicit reason. A failed or partial import may be
  retried with the same archive identity.
- Do not send a sensitive local path to the backend, unless the contract needs it and it is sanitized.

### Device credential

- Scope the credential to the configured instance and to the upload and operation permissions that the
  agent needs.
- Support revocation and a new registration.
- Never put a token in preferences, a command-line argument, a log, a crash report or an exported
  diagnostic.
- Keep several Ratatoskr instances or profiles separate.
- Show the connection and the account to the user before an upload.

### Transfer

- A large upload is resumable or safe to retry. Stream the bytes, and bound memory and concurrency.
- Send the provider hint, size, hash and acquisition metadata through the documented contract, with the
  idempotency key of the archive.
- Check that the acknowledgement of the backend has the expected hash and size, or the archive
  reference.
- Store the operation ID before you treat the request as accepted.
- Keep authentication, network, size, policy, validation and server failures distinct. `README.md`
  (Ratatoskr API interaction) has the route table.
- A cancellation must not corrupt local state.

### Offline queue

- The queue survives a restart. The source and the managed archive survive every retry state.
- Reachability is a hint; the real request decides whether the network works.
- Use bounded exponential backoff with jitter, and respect the retry hint of the server. Do not spin or
  drain the battery while offline.
- Let the user retry, pause and cancel.
- Tell the user once about a failure that continues.
- Ask for a new pairing when the device credential is revoked or expired.

## Status, reminders and UI

### Import status

Track the operation until a terminal state. Show separately: the upload, the stored and verified raw
archive, the detected provider and schema, the import result, the counts that the backend exposes, the
completeness class with its warnings, missing assets and unknown records, and a link to the detailed
report.

Updates may arrive twice or out of order. Apply them idempotently with the sequence, version or
timestamp of the contract.

### Reminders

A reminder helps the user locally and does not automate the provider. A policy may remind the user when
no raw archive was stored for N days, when a downloaded archive is not uploaded yet, or that a download
link may expire. It keeps ChatGPT and Claude separate, and stays quiet after a recent successful
import. The user can disable or snooze it per provider.

- Use local notifications, with generic text on the lock screen by default.
- Do not claim that a provider email or link exists unless an integrated source saw it.
- Do not repeat a reminder that the user acknowledged or snoozed.
- Store the reminder state locally and visibly.

### UI and background work

- A UI command enqueues an explicit operation. It does not change files or the network behind the
  worker.
- Background work follows the macOS rules for lifecycle, sandbox, power and notifications. Launch at
  login stays visible and under the control of the user.
- Show the provider hint, a hash prefix, the size, the state, the last attempt, an actionable error and,
  in the local UI only, the path.
- Offer reveal and open actions that do not execute archive content. Do not render archive HTML or
  messages.
- A destructive cleanup asks for confirmation and shows which copy remains.
- An uninstall does not delete archives silently.

## Privacy and diagnostics

- Do not inspect message content for routing, telemetry or notifications.
- Use hash prefixes and local IDs in diagnostics.
- A diagnostics export is opt-in, redacted and shown to the user before it is saved.
- Do not attach an archive or a journal secret to a crash report.
- Protect the permissions of the journal and the archive, and record local deletions and diagnostic
  exports in the local audit where they exist.

Local status may cover the watcher health and its last event; candidates that were found, stabilized or
rejected; bytes hashed, copied and uploaded; duplicates; queue depth and retry state; durations with a
failure class; completeness outcomes; the reminder state; and the app version with the configured
endpoint in a non-sensitive form. Prefer local diagnostics. Remote telemetry must be explicit, must
preserve privacy, and must be off or configurable as the product policy says.
