# Security-scoped folder access

How the agent keeps access to the folders that the user picked, and how it reports a folder that it cannot
read.

- When the user picks a folder, the agent stores a security-scoped bookmark. The stored bytes alone resolve
  to the same readable folder after a restart, without the picker.
- Each registered folder has one access state. A folder that cannot be resolved stays in the list and never
  looks healthy.

| State | Cause | What the settings show |
| --- | --- | --- |
| accessible | the folder resolves and is readable | Accessible |
| needs reauthorization | the bookmark is corrupt, cannot be resolved, or is stale | Needs re-authorization - pick the folder again |
| missing | the bookmark resolves, but the folder does not exist | Folder is missing |
| denied | the system refuses to read the folder | Access denied |

- The agent can release the access to a folder. After that it holds none until the next successful
  resolution. Today it releases only when the user removes the folder. A disabled folder keeps its access
  until the agent quits.
