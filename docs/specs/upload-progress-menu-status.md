# Upload status in the menu

The upload rows of the status menu. They come from the same durable queue state that the uploads use, and they
change when that state changes.

- One title sums up the queue. The first matching row wins:

| State | Title |
| --- | --- |
| the journal refused the last write of an upload | `Upload state could not be saved` |
| an upload runs | `Uploading 1 archive (40%)` |
| a retry waits for its time | `1 upload retry queued` |
| an upload is paused | `1 upload paused` |
| an upload failed, but not because the import was cancelled | `1 upload need attention` |
| uploads wait | `1 upload queued` |
| nothing waits | `No uploads queued` |

- The percentage counts the acknowledged bytes of the running uploads.
- An interrupted upload shows as a queued retry, never as complete.
- "Uploads" offers Pause, Retry Now and Cancel for each queued archive that allows it, and Pause and Cancel
  for a running upload. For an archive whose import failed or was cancelled, it offers only
  [Send Again](durable-offline-upload-queue.md#send-again).
- The menu shows only counts, percentages, generic states and a local id of 8 characters. It never shows an
  archive filename, a path, archive content, a credential, a full digest or a private backend error.
