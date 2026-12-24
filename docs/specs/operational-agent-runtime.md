# Agent runtime

The one long-lived runtime that connects watching, archiving, uploading, polling, reminders and the
Obsidian vaults. Every user surface reads from it.

## Lifecycle

- A normal launch starts one runtime, and the runtime starts each component once.
- A reconciliation runs at startup, every 30 seconds, after the Mac or its screens wake, and when the
  network comes back. It reads the folders again, scans them, runs the queue, polls the operations and
  evaluates the reminders.
- Only one reconciliation runs at a time. Triggers that arrive meanwhile become one further pass, so an
  archive in flight never gets a second operation or upload.
- A reconciliation starts the uploads and does not wait for them, so a long upload does not hold the
  scans, the polling or the reminders. The operation of a finished upload is polled at the next
  reconciliation.
- Quit stops the running uploads at once, waits for the reconciliation in progress, stops the components, and then ends the process.

## From file to result

- A stable file is classified, preserved, written to the journal, uploaded, and polled until its status is
  terminal. A terminal status moves the entry to `confirmed`.
- Only a file that is labelled ChatGPT or Claude is preserved and queued, with strong or probable
  confidence. Any other file stays in its folder as unprocessed.
- Two archives for different providers proceed independently, each on its own route.
- An archive with a known digest creates no second entry and no second import, also after a restart.
