# Watched folder preferences

The list of folders that the user chose, in `folder-preferences.json`, and the settings that manage it.

## Entries

- Each entry holds a generated stable id, the display path, the enabled flag (default on), the archive policy
  and the bytes of a security-scoped bookmark. Reloading the file gives the same entries.
- Adding a folder that is already in the list changes nothing and gives the existing entry.
- The policy is `archiveAfterUpload` (default) or `preserveInPlace`. The enabled flag and the policy survive a
  reload. The agent records the policy with each archive, but both policies behave the same today: the agent
  copies the archive before the upload and leaves the original in its folder.

## Validation

- The file must declare `schemaVersion` 1. An unknown top-level field, a duplicate folder id and an empty
  bookmark are errors that name the field or the entry.
- Each of these errors names the file path and the reason. It never holds the raw file content. A file that is not
  valid JSON, or that lacks another field, also fails, but its error does not name the file.
- Without a file, the list is empty.

## Settings window

- "Settings…" in the status menu shows one row per folder: the display path, an enable toggle, the archive
  policy, "Remove…" and the [access state](security-scoped-folder-access.md).
- "Add Folder…" opens the system folder picker. The agent saves the file atomically before the folder appears
  in the list. When the save fails, the list stays unchanged and the window says that the folder could not be
  added.
- Removing asks for a confirmation. Declining it changes nothing.
- A removal releases the access to the folder and deletes the entry with its bookmark. Archives that were
  already imported are not affected. When the save fails, nothing is shown, and the folder is back after a restart.
