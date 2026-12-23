# Watched item reminders

A local notification for files that wait too long in a watched folder. The text and the permission rule are in
[terminal-import-notifications.md](terminal-import-notifications.md).

- An enabled folder is eligible when it holds at least one unprocessed file whose age is 24 hours or more. The
  age counts from the modification time of the file.
- Disabled folders, processed files, younger files and rejected files do not make a folder eligible.
- A folder gets at most one reminder for one continuing condition. After it has no eligible file, a new
  condition can give a new reminder.
- A reminder is not sent while the notification permission is missing or while the stored snooze time of the
  folder is in the future. The agent has no control that sets a snooze yet.
- The state is in `reminder-state.json` (mode `0600`) and survives a restart.
