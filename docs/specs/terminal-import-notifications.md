# Notifications

The local macOS notifications of the agent. When a watched-item reminder is due is in
[watched-item-reminders.md](watched-item-reminders.md).

## Permission

- Before each delivery, the agent asks the system for its authorization. It delivers only when the answer is
  authorized.
- When the authorization is denied or unavailable, the agent sends nothing and records no delivery. The import
  status stays stored.
- The agent never asks the user for the permission.

## Import notices

- A terminal import status gives one notice. The agent records the delivery after the system accepts the
  notice, and never sends a second one for the same status. A new round of the
  archive gets a notice of its own.
- The agent tries only when it first sees the terminal status. A notice that could not go out then is not sent
  later.

## Texts

| Cause | Title | Body |
| --- | --- | --- |
| complete | Archive import complete | Your archive import has completed. |
| with gaps, or unverified | Archive import needs attention | Your archive import completed with information to review. |
| failed | Archive import failed | Your archive import could not be completed. |
| cancelled | Archive import cancelled | Your archive import was cancelled. |
| watched items | Watched items need attention | Open Ratatoskr to review watched items. |

The texts are fixed. A notification never holds a provider, an archive id, a filename, a folder name, a path,
content, a count, a report reference, a hash, a URL, a credential or a backend diagnostic.
