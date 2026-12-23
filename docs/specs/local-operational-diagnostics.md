# Local diagnostics

The Diagnostics window, which tells the user what stops the agent from working. The support report uses
the same snapshot.

## What it shows

"Diagnostics…" in the status menu opens a window with six rows and the action "Export Support
Report…". Each row reports its own state and never invents success.

| Row | States |
| --- | --- |
| Folder access | the counts of accessible, needs reauthorization, missing and denied folders, or unavailable |
| Notifications | authorized, or denied or unavailable |
| Disk space | the available bytes, or unavailable |
| Journal | healthy with its entry count, requires attention, or unavailable |
| Queue | the queued, active, retrying, paused and failed counts, or unavailable |
| Updates | manual download, with the current version or "current version unavailable" |

- After a safe stop on corruption, the journal requires attention.
- Opening the window during an upload can damage the journal, see the known defect in
  [durable-local-journal.md](durable-local-journal.md#recovery).
- The queue counts exist only when the journal is healthy. They are never derived from data that the
  agent does not trust.

## Updates

- The row says that updates are checked by hand and shows the bundled short version when it is readable.
  A development or test process has no readable version.
- The agent makes no network request, claims no newer version and asks for no permission for this row.

## Privacy

The snapshot and the window never hold a folder display name, a filename, a full path, archive content,
a credential, an endpoint URL, a private backend error, a full digest or an upload token. A denied folder
appears only as a count.
