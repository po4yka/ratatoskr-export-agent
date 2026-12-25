# Backend import status

The status of each archive as the agent knows it, from its own journal and from valid Platform
operation answers. The user sees it as one menu row per archive.

## Status of an archive

| Platform operation status | Status in the agent | Menu text |
| --- | --- | --- |
| none, before the upload | `archived` (local) | Archived locally |
| none, while the server [has no room](durable-offline-upload-queue.md#the-server-has-no-room) | `archived` (local) | Waiting: the server has no room for this archive |
| none, during the upload | `uploading` (local) | Uploading |
| none, the upload ended because the import was [cancelled](durable-offline-upload-queue.md#an-import-that-was-cancelled) | `archived` (local) | Import cancelled |
| `accepted`, `queued`, `running` | `processing` | Processing |
| `succeeded` or `partially_succeeded`, valid summary, `completeness` is `complete` | `importedComplete` | Imported complete |
| the same, any other valid completeness | `importedWithGaps`, with the reported gap count | Imported with gaps |
| the same, no valid summary | `unverified` | Import status unverified |
| `failed` | `failed` | Import failed |
| `cancelled` | `cancelled` | Import cancelled |

- `importedComplete`, `importedWithGaps`, `failed`, `cancelled` and `unverified` are terminal. `unverified` is
  never presented as a completed import.
- A summary is valid only in a result of kind `ai_archive.import` whose `target` is
  `ai_archive:<archive id>`, with a UUID archive id, a provider and no negative count. `complete` needs
  a gap count of 0. `conversations_complete`, `structurally_partial`, `assets_partial`, `unknown` and
  `failed_validation` need a gap count above 0.
- The backend error text is never shown.
- An older version stored a cancelled import as `failed`. Such an entry keeps the text "Import failed".

## Polling

- The agent polls `GET /v1/operations/{id}` for an uploaded archive until its status is terminal.
- The upload queue can learn the end first, from
  [an open after the end](durable-offline-upload-queue.md#an-open-after-the-end). The next poll then gives the notice
  and confirms the entry as usual.
- For an upload that failed for good, the queue asks the same route once. The rule is in
  [durable-offline-upload-queue.md](durable-offline-upload-queue.md#an-operation-that-ended).
- It stores the last valid observation: the operation id, the status and the observation time. The menu
  row shows that time as "last known".
- When a poll is unreachable or its answer is invalid, the stored observation stays as it is. The agent
  never invents a newer processing, complete, partial or failed state.
- A terminal status never changes to another status within a round. After a failed or cancelled import, the user can
  start a new round with [Send Again](durable-offline-upload-queue.md#send-again), which starts without a status. An answer with an older `status_changed_at` than
  the stored one, or with none when one is stored, is ignored.

## Where the status appears

- The menu, the diagnostics and the notifications read the same durable state and show only
  privacy-safe facts. The diagnostics show the queue counts.
- A terminal result causes at most one generic notification. The rules are in
  [terminal-import-notifications.md](terminal-import-notifications.md).
