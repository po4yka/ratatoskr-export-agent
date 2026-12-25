# Ratatoskr Export Agent Architecture

> Status: target architecture, partly implemented. `README.md` (Components and Project status) states what exists today; where the two differ, this document describes the target.

## 1. Purpose

`ratatoskr-export-agent` is a local macOS client that transports official ChatGPT and Claude Data Export archives into Ratatoskr.

It is responsible for:

- monitoring an explicitly selected inbox directory;
- detecting completed archive downloads;
- identifying likely ChatGPT and Claude exports without parsing provider content deeply;
- streaming hash and duplicate detection;
- preserving a local immutable copy;
- durable offline upload to Platform;
- tracking server-side import operations;
- presenting completeness results and backup freshness;
- reminders and local notifications;
- registered-device authentication using Keychain.

It does not log in to ChatGPT or Claude, store provider passwords/cookies, request exports through undocumented endpoints, or parse provider-specific archive schemas. Parsing belongs to `ratatoskr-chatgpt` and `ratatoskr-claude`.

## 2. Architectural position

```mermaid
flowchart LR
    User[User]
    Downloads[Browser downloads]
    Inbox[Selected Ratatoskr Inbox]
    Agent[Export Agent]
    Keychain[macOS Keychain]
    LocalArchive[Local immutable archive]
    Platform[ratatoskr-platform]
    ChatGPT[ratatoskr-chatgpt]
    Claude[ratatoskr-claude]

    User --> Downloads
    Downloads --> Inbox
    Inbox --> Agent
    Agent --> Keychain
    Agent --> LocalArchive
    Agent --> Platform
    Platform --> ChatGPT
    Platform --> Claude
```

The client transports archives and displays progress. Provider archive authority remains on the server-side archive service.

## 3. Repository and target structure

```text
ratatoskr-export-agent/
├── App/
│   ├── ExportAgentApp.swift
│   ├── Scenes/
│   └── Commands/
├── Packages/
│   ├── AgentCore/
│   ├── InboxWatcher/
│   ├── ArchiveClassifier/
│   ├── TransferQueue/
│   ├── LocalJournal/
│   ├── DeviceAuth/
│   ├── PlatformClient/
│   ├── Notifications/
│   └── TestSupport/
├── Helper/
│   └── BackgroundAgent/
├── Tests/
├── docs/
└── project configuration
```

This is the target decomposition. Today one SwiftPM package holds `AgentCore`, `AgentLog` and the app target, and there is no separate helper. Domain, filesystem, network, and UI concerns remain separable and testable.

## 4. Runtime components

### 4.1. Main application

The SwiftUI macOS app provides:

- onboarding and server pairing;
- inbox and archive-directory selection;
- queue and history views;
- import operation progress;
- completeness reports;
- reminder and notification settings;
- diagnostics and manual retry;
- secure device revocation/logout.

### 4.2. Background component

A background helper or launch mechanism performs bounded work when the main window is closed:

- observe selected directory changes;
- resume pending hashing/uploads;
- refresh operation status;
- deliver local notifications.

It must respect macOS lifecycle, sandbox, energy, and distribution constraints. A persistent LaunchAgent is used only when appropriate to the chosen distribution model; otherwise the architecture uses supported app background mechanisms and user-visible launch behavior.

### 4.3. Shared core

The main app and background component share domain and persistence packages rather than duplicating queue logic.

## 5. Local data ownership

The agent owns only local transport state:

```text
device registration metadata
selected directory bookmarks
archive fingerprints
local archive locations
transfer queue items
transfer attempts
server operation references
completeness summaries
reminder state
notification preferences
diagnostic events
```

It does not store normalized conversations, projects, messages, or provider archive database entities.

## 6. Directory access architecture

### 6.1. User-selected locations

The user explicitly selects:

- an inbox directory;
- an optional immutable archive directory.

Sandboxed builds store security-scoped bookmarks and reacquire scoped access only when needed.

The agent does not scan all of `~/Downloads`, browser profiles, Mail data, or unrelated filesystem locations by default.

### 6.2. File observation

The watcher converts filesystem notifications into debounced scan requests. Notifications are hints; the directory journal is authoritative.

```mermaid
flowchart TD
    Event[Filesystem event]
    Debounce[Debounce and coalesce]
    Scan[List selected inbox]
    Candidate[Identify new candidates]
    Stable[Check completed/stable file]
    Journal[Reserve journal item]
    Process[Hash and classify]

    Event --> Debounce --> Scan --> Candidate --> Stable --> Journal --> Process
```

A periodic low-frequency reconciliation scan handles missed events.

## 7. Completed-download detection

The agent does not process a file merely because it appears.

A candidate is considered stable only after criteria such as:

- no known temporary-download extension;
- regular file, not symlink/device;
- size and modification time unchanged across a stability interval;
- file can be opened for read;
- archive central directory/container can be inspected safely;
- no active transfer/journal lock;
- size remains under configured policy.

If the file changes after hashing starts, the attempt is invalidated and retried from the beginning.

## 8. Archive classification

Classification is intentionally shallow.

Inputs:

- filename metadata;
- archive container structure;
- small bounded reads of known manifest/JSON filenames;
- provider-specific high-level signatures;
- MIME/container validation.

Outputs:

```text
provider candidate: ChatGPT | Claude | Unknown
confidence
archive fingerprint
observed file metadata
warnings
```

The agent does not normalize conversations or projects. Ambiguous archives can be held for user selection or uploaded as an explicitly selected provider import with warnings.

## 9. Hashing and fingerprinting

### 9.1. Streaming hash

SHA-256 is computed by streaming reads with cancellation and progress. The agent never loads the full archive into memory.

Fingerprint:

```text
sha256
byte size
stable file identity where available
observed modification timestamp
provider classification
```

SHA-256 plus size is the primary duplicate key. Filesystem identity is an optimization, not durable content identity.

### 9.2. Duplicate handling

Possible outcomes:

```text
new archive
already preserved locally
already uploaded and imported
same content under another filename
previous upload incomplete
same hash with inconsistent metadata -> diagnostic review
```

Duplicate detection never deletes user files automatically.

## 10. Local immutable archive

After successful hashing, the agent preserves the original bytes. Today the archive root is a folder of the application support directory, and the record of each copy is its journal entry; a user-selected root and the `manifests/` folder below are the target.

```text
<archive-root>/
├── chatgpt/YYYY/MM/<sha256>.zip
├── claude/YYYY/MM/<sha256>.zip
└── manifests/<sha256>.json
```

Rules:

- copy to a temporary destination;
- verify destination size/hash;
- atomically rename into final content-addressed path;
- never overwrite different content;
- retain original file unless the user explicitly enables a safe move policy;
- record the local archive manifest in the journal.

The local copy complements server/off-host backup; it is not proof that server import completed.

## 11. Durable journal

The journal is the source of truth for agent workflow. Today it is one append-only JSON-lines file with a checksum per record, `archive-journal.jsonl`, and its states are the `JournalState` enum. The entities and the state machine below are the target.

Suggested entities:

```text
watched_directories
archive_items
local_copies
transfer_jobs
transfer_attempts
server_operations
completeness_results
reminders
diagnostic_events
```

### 11.1. Archive item state machine

```text
discovered
-> waiting_for_stability
-> hashing
-> classified
-> locally_preserving
-> ready_to_upload
-> uploading
-> uploaded
-> server_importing
-> completed
```

Alternative states:

```text
duplicate
paused
retry_wait
needs_user_input
failed_permanent
cancelled
```

State transitions are transactional. Restarting the app resumes from the last durable state.

## 12. Device authentication

The agent authenticates to Platform as a registered device, not with ChatGPT/Claude credentials.

### 12.1. Pairing

```mermaid
sequenceDiagram
    participant A as Export Agent
    participant U as User browser/session
    participant P as Platform
    participant K as Keychain

    A->>P: Request device pairing challenge
    P-->>A: Short-lived code/URL
    A-->>U: Present pairing flow
    U->>P: Approve device
    P-->>A: Device credential or exchange token
    A->>K: Store credential securely
```

### 12.2. Credential rules

- store device secrets in Keychain;
- bind tokens to server origin and device ID;
- rotate and revoke credentials;
- use short-lived access tokens where practical;
- never store credentials in preferences, logs, crash reports, or journal plaintext;
- validate TLS and configured server identity;
- require explicit approval when changing server origin.

## 13. Upload architecture

### 13.1. Upload request

The agent creates an import operation using:

- provider classification;
- archive hash and size;
- local observed timestamps;
- client/device metadata;
- idempotency key;
- no provider credentials.

Platform returns an operation and upload strategy, such as direct server upload or a short-lived BlobStore upload URL.

### 13.2. Resumable transfer

Large archives require resumable or restart-safe transfer.

```text
reserve server import
-> obtain upload session
-> stream chunks with bounded memory
-> persist acknowledged offset/parts
-> finalize upload with hash
-> server verifies bytes
-> start provider import
```

The exact multipart protocol is versioned. A process crash or network loss resumes without creating duplicate imports.

### 13.3. Idempotency

A stable idempotency key derives from device, archive hash, provider, and logical import intent. Retrying returns the same operation when the payload matches.

## 14. Offline queue and scheduling

The agent is offline-first.

Queue policy considers:

- network reachability;
- metered/expensive connection setting;
- battery/power state if relevant;
- user pause;
- server backoff/`Retry-After`;
- upload concurrency;
- archive priority and age.

Backoff is exponential with jitter and bounded. Permanent validation/auth failures require user action rather than infinite retry.

### 14.1. Classifying Platform answers

The agent classifies every failed answer on the archive routes by route (XR-021 CONTRACTS.md section R5-05):

| Route | Answer | The agent |
| --- | --- | --- |
| any | `401` with `platform.auth.unauthenticated`, `403`, `413` | permanent (see above) |
| any | `409` with `platform.ai_archive.cancelled` | end the upload as "Import cancelled"; only Send Again goes on |
| `open` | `409` with `platform.ai_archive.ended` | ask the operation how it ended; a stale one is sent again in a new round |
| `prepare`, `open` | `400`, `422`, `409` (`409` is the same idempotency key with another body) | permanent |
| `prepare`, `open` | `404` (Edge has not observed the receiver yet) | retry with backoff, counted by the attempt bound |
| `status`, `chunk`, `finalize` | `404` (Edge expired, failed or dropped the token) | reopen the session |
| `chunk`, `finalize` | `400` | retry; the next attempt reconciles through `status` |
| any | `408`, `429`, `5xx` | retry with backoff, honouring `Retry-After` |
| any | any other `4xx` | permanent |

When no route rule applies and the body parses as an error envelope, its `retryable` member decides: `retryable: true` retries an otherwise permanent `4xx`, and `retryable: false` on a `5xx` or `429` is permanent. The route rules come first because Platform marks the `404` for a dead session `retryable: false`, yet reopening is the recovery.

A resumption token that Edge dropped is not retried: the agent discards the token and the acknowledged chunks, and the next run opens a new session for the same operation with a new `Idempotency-Key` (the journal key plus `/session-<n>`) and sends the chunks again. One entry reopens at most `maxSessionReopens` times (default 3, kept in the journal checkpoint); the fourth drop fails the entry with the reason `session_expired`.

Retries are bounded. `UploadRetryPolicy.maximumAttempts` (default 24, about one day at the 5 s initial delay doubling to the 3600 s cap) counts consecutive retryable failures; the next one fails the entry with the reason `retries_exhausted`. A stop by the agent itself (pause, sleep, network loss, quit) does not count, and a chunk the receiver acknowledged resets the count. A failed entry shows its reason in the status menu ("Upload failed (retries exhausted)", "Upload failed (session expired)", "Upload failed (the server has no room for this archive)"), keeps its preserved archive, and waits for Retry Now, which gives it a fresh attempt and reopen budget.

## 15. Operation tracking

After upload, the server performs provider-specific parsing and reconciliation.

The agent observes:

```text
accepted
queued
running
succeeded
partially_succeeded
failed
cancelled
```

Progress can use SSE when the app is active and polling/background refresh otherwise.

The local item remains `server_importing` until a terminal operation result is durably stored.

## 16. Completeness presentation

The agent displays server-produced summaries, for example:

```text
projects discovered
conversations discovered
messages discovered
attachments stored/missing
unknown record variants
completeness classification
warnings
```

The agent does not independently reinterpret server parser details. It stores a bounded summary plus operation/report reference.

A successful upload and a complete archive import are separate statuses.

## 17. Backup freshness and reminders

The agent tracks last successful snapshot per provider/account.

Freshness states:

```text
current
due soon
overdue
never backed up
import incomplete
```

Reminders can be monthly, weekly, or user-defined. They remind the user to request/download an official export; they do not automate provider login.

The implemented watched-item reminder seam is narrower: an enabled folder becomes eligible when an
unprocessed observation reaches its positive age threshold. The coordinator persists only opaque
folder IDs, last-delivered condition, snooze time, and evaluation time. A continuing condition is
delivered once, clearing the condition rearms it, and denied notification permission remains silent.

Notifications may include:

- new export detected;
- upload completed;
- import completed/partial/failed;
- export link likely expiring, when inferred from user-provided email/metadata through an approved integration;
- backup overdue.

## 18. User interface architecture

Primary views:

```text
Dashboard
  backup freshness by provider
  pending/active jobs

Inbox
  discovered archives
  classification and warnings

History
  local archive and server import results

Import detail
  hashing/upload/progress/completeness

Settings
  server, directories, reminders, network, notifications

Diagnostics
  sanitized state and retry tools
```

The UI observes shared durable state rather than maintaining independent workflow state.

## 19. macOS lifecycle and background execution

The architecture separates durable work from process lifetime.

- filesystem events trigger journal work, not long in-memory chains;
- hashing/upload tasks are cancellable and checkpointed;
- background execution uses supported macOS mechanisms appropriate to distribution;
- the agent avoids busy polling and excessive wakeups;
- UI termination does not corrupt queue state;
- helper and app coordinate through a narrow shared journal/service interface;
- upgrades preserve resumable jobs; while development status holds, the journal uses one current schema definition and no migrations.

## 20. Filesystem safety

- only regular files inside selected scopes are processed;
- symlinks are rejected or resolved under strict scope policy;
- path traversal inside archives is inspected but never extracted by the agent;
- file changes invalidate active hashing/upload;
- local archive destination uses content-derived names;
- copy/rename operations are atomic where supported;
- disk free space is checked before local preservation;
- cleanup never removes original downloads or verified archives without explicit user policy.

## 21. Privacy architecture

The agent sees raw private exports and therefore minimizes exposure.

- no archive content, conversation text, filenames, or provider data in analytics;
- logs use internal item IDs, byte counts, hashes only when safe, and error classifications;
- raw archives are never attached to crash reports;
- local journal stores minimum metadata;
- UI thumbnails/previews are avoided unless explicitly implemented with safe parsing;
- temporary files use protected locations and are removed after use;
- diagnostics export is sanitized and user-reviewed;
- server upload uses TLS and authenticated requests.

## 22. Commands and API contracts

Platform calls the agent makes:

```text
POST /v1/devices/pair
POST /v1/sessions/device
POST /v1/sessions/refresh
POST /v1/ai-archives/{provider}
POST /v1/ai-archives/{provider}/{operation}/uploads
GET  /v1/ai-archives/{provider}/{operation}/uploads/{token}/status
PUT  /v1/ai-archives/{provider}/{operation}/uploads/{token}/chunks/{index}
POST /v1/ai-archives/{provider}/{operation}/uploads/{token}/finalize
GET  /v1/operations/{id}
```

`{provider}` is `chatgpt` or `claude`. `POST /v1/ai-archives/{provider}` prepares the operation, the `uploads` routes carry the resumable transfer, and `GET /v1/operations/{id}` is the polled import result.

The public API is defined by `ratatoskr-platform` and `ratatoskr-contracts`. The agent uses a generated or strongly typed client and does not call ChatGPT/Claude services directly.

## 23. Failure model

### Transient

- file temporarily locked or incomplete;
- network unavailable;
- server timeout/throttling;
- background execution interrupted;
- local archive destination temporarily unavailable.

### User-action required

- unknown/ambiguous provider archive;
- device authorization expired or revoked;
- server origin changed;
- inbox/archive directory permission lost;
- disk full;
- archive exceeds configured policy.

### Permanent for one item

- file disappeared before preservation;
- hash changes repeatedly;
- invalid archive container;
- server rejects provider/type definitively.

Failures preserve journal state and original files. Retrying is explicit and idempotent.

## 24. Security boundaries

- No provider passwords, MFA secrets, browser cookies, or undocumented session tokens.
- No automated ChatGPT/Claude login or export request.
- Keychain stores only Ratatoskr device credentials.
- Directory access is user-selected and scoped.
- Archives and filenames are hostile input.
- Upload destinations are accepted only from the configured trusted Platform origin.
- Redirects do not silently move uploads to arbitrary origins.
- Logs/crashes exclude archive content and credentials.
- Background helper has no broader privileges than required.
- Updates, code signing, entitlements, and notarization follow the selected macOS distribution model.

## 25. Observability and diagnostics

Local diagnostic counters:

```text
files_discovered
files_waiting_for_stability
hash_duration
archives_classified
classification_unknown
local_copy_duration
upload_bytes
upload_duration
upload_retries
operation_age
imports_completed/partial/failed
last_successful_backup_age
journal_schema_failures
```

Diagnostics are local-first and sanitized. Optional server telemetry sends only bounded operational metadata under user policy.

The implemented Diagnostics panel assembles one immutable snapshot from security-scoped folder access,
macOS notification authorization, current archive-volume capacity, local journal health, and a queue
projection trusted only when the journal opens cleanly. Journal corruption reports
`requiresAttention` and makes queue depth unavailable. Update diagnostics report manual-download mode
and the exact bundled short version when available. They have no update endpoint, timer, comparison,
download, install, entitlement, or network client.

Support reports are redacted by construction rather than scrubbed after encoding. The default closed
schema admits only application/build facts, bounded states and counters, byte sizes, local item IDs,
and 12-character digest prefixes. A complete JSON preview precedes local atomic save, and export has no
network seam. Optional detail selection is per item and field; paths and credentials remain prohibited.

## 26. Testing architecture

### Unit

- stable-file detection;
- provider classification;
- hash/fingerprint and duplicate logic;
- journal state transitions;
- retry/backoff decisions;
- freshness/reminder calculation;
- reminder threshold, suppression, snooze, permission, and rearm behavior;
- diagnostics state assembly with journal-corruption fail-closed behavior;
- support-report default redaction, explicit field selection, and preview-byte export;
- operation result mapping.

### Filesystem integration

- atomic/incremental download simulations;
- file mutation during hashing;
- symlink and permission cases;
- disk-full/local-copy recovery;
- watcher event loss followed by reconciliation scan;
- security-scoped bookmark renewal.

### Network integration

- pairing and token rotation;
- resumable upload interruption;
- server idempotency;
- TLS/origin validation;
- `Retry-After` and offline queue;
- SSE reconnect/polling fallback.

### Persistence

- fresh creation and validation of the current journal schema;
- process restart at every workflow state;
- duplicate archives under different names;
- corrupted journal recovery strategy.

### Privacy/security

- assert no content in logs;
- Keychain access failures;
- malicious filenames and archives;
- untrusted upload URL rejection;
- sanitized diagnostics.

### Workspace end-to-end

- detect synthetic ChatGPT/Claude export;
- preserve local copy;
- upload through Platform;
- import in owning archive service;
- receive completeness report;
- retry without duplicate server import.

## 27. Distribution architecture

ADR-0007 selects a direct-distribution notarized app with App Sandbox. The committed entitlement
allowlist grants only sandbox containment, user-selected read/write access, and outbound network client
access. Persistent folder authority remains in security-scoped bookmarks; Keychain uses the app's
default access boundary. The user can opt in to launch at login, which registers the app itself. There is no
privileged helper, LaunchAgent, broad Downloads/home grant,
incoming network grant, update feed, or updater process.

SwiftPM remains the build graph. Normal CI assembles and smoke-tests an ad hoc sandbox bundle but
rejects it as release evidence. Owner-authorized CI imports one Developer ID Application identity into
an ephemeral Keychain, enables hardened runtime and a secure timestamp, submits through `notarytool`,
staples the ticket, checks Gatekeeper, and publishes only the validated final ZIP. The current absence
of owner credentials blocks notarization evidence without blocking local development.

## 28. Architectural invariants

1. The agent transports official user-downloaded archives; it does not acquire them through provider login automation.
2. Provider-specific parsing belongs to ChatGPT/Claude services.
3. Directory access is explicit and narrow.
4. A file is processed only after stability checks.
5. Hashing and upload are streaming and bounded.
6. Original bytes are preserved before optional file movement.
7. Queue and workflow state are durable across process restarts.
8. Device credentials live in Keychain.
9. Upload and server import are separate states.
10. Duplicate retries are idempotent.
11. Archive content never enters logs, analytics, or crash reports.
12. The agent communicates only with Platform public APIs.
13. User files are never deleted automatically without explicit policy.
14. Background behavior respects supported macOS lifecycle and distribution constraints.

## 29. Evolution

Initial milestones:

1. SwiftUI shell, server pairing, Keychain, and local journal.
2. User-selected inbox and reconciliation scan.
3. Stable-file detection, streaming hash, and provider classification.
4. Local immutable archive copy.
5. Platform import reservation and resumable upload.
6. Operation tracking and completeness UI.
7. Background resume and notifications.
8. Watched-item reminder policy and operational diagnostics. (Delivered)
9. Redacted, reviewable local support report export. (Delivered)
10. Sandboxed distribution structure, manual update mechanism, recovery runbook, and privacy audit. (Delivered; owner notarization and clean-machine evidence pending)

Changes to provider-login policy, filesystem scope, device credential model, or automatic deletion require ADRs and coordinated workspace changesets.
