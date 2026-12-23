# Stable download detection

When a file in a watched folder counts as a finished download. Only then does the agent classify and preserve
it.

## Quiet interval

- A file is stable when its byte size and its modification time stay the same for 30 seconds. The time counts
  from the first time that the agent sees the path, not from the modification time.
- Any change of the size or the modification time starts the 30 seconds again.
- The result records how long the file was quiet.

## Writer check

- The agent also tries to open the file for writing, without creating or truncating it. When the system
  refuses, the file stays pending, even when it looks quiet. This also holds for a file that the agent may only
  read.
- A successful open does not prove that no other process writes. The quiet interval is the real evidence.

## Rejected files

A file is rejected at once, without waiting, for these reasons:

| Reason | Cause |
| --- | --- |
| `notRegularFile` | a directory, a symlink, a device or another special file |
| `unreadable` | the agent cannot read the content |
| `exceedsSizeLimit` | larger than `maxArchiveBytes` |
| `temporarySuffix` | the name ends in `.download`, `.crdownload`, `.part` or `.partial`, in any case |

- A rejected file is never queued, but the next scan examines it again. The reason is not shown to the user.
- After a rename to a final name, the file is a new candidate and waits the full 30 seconds from there.
