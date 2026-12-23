# Inbox folder watching

How the agent finds files in the watched folders. Which file counts as a finished download is in
[stable-download-detection.md](stable-download-detection.md).

## What it watches

- The agent watches only the enabled folders whose access works. It looks at the direct content of a folder,
  not at its subfolders.
- A start scans every folder, so files that were already there are found like new ones. A folder that the user
  adds, enables or changes is picked up without a restart.

## Events and scans

- File system events (FSEvents) are only hints. The scan of the directory decides.
- Events within 0.5 seconds of each other become one scan, 0.5 seconds after the last event. An event after a
  scan causes a further scan.
- Repeated events for one path give one candidate with one result. A path that was processed is not examined
  again while the agent runs and its folder stays the same.
- A file whose processing failed is tried again after the next quiet interval.

## Failures and stop

- A folder that vanishes, cannot be read, or cannot be observed becomes degraded with the reason `missing`,
  `unreadable` or `monitorFailed`. It gives no candidates. Every other folder goes on.
- A folder that is gone or unreadable at a reconciliation leaves the watch list, and comes back when a later
  one can read it.
- Stop ends all scans and results, waits for the file in process, and leaves no observation. A second stop
  does nothing.
