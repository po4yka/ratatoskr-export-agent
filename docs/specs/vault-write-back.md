# Vault write-back

How the agent applies the writes that `ratatoskr-notes` queued for a vault on the `cli` channel. The queue and the
results follow `docs/specs/notes-write-delivery.md` of `ratatoskr-workspace`, and the link rewrites follow
`docs/specs/notes-link-rewrite.md` there.

## Reading the queue

- Every 15 seconds the agent reads `GET v1/notes/connections/{id}/device-operations` in pages of up to 256 and
  applies the operations in order. A later page has `?after=<cursor>`, and the part after `?` is sent as the
  query of the URL.
- Before the first operation of a pass, the agent checks that the app runs and that `obsidian version` answers.
- While the Obsidian app does not run, the agent does not run the CLI, change the vault or report a result. The
  operations stay in the queue. The status is `awaitingObsidian`, and the menu shows
  `Vault <name>: waits for Obsidian`.
- Each CLI command runs on its own thread, `obsidian-cli`, and never on the cooperative pool.

Tests: `Tests/AgentCoreTests/ObsidianCliApplyTests.swift`, `Tests/AgentCoreTests/NotesChannelHTTPTests.swift`,
`Tests/AgentCoreTests/VaultSyncObsidianStatusTests.swift`, `Tests/AgentCoreTests/VaultStatusMenuProjectionTests.swift`.

## Refused paths

The result is `failed` with `notes.write.unsafe_path` when the path, the target path or a linking note:

- is absolute, or has an empty segment, a segment that starts with `.` (so also `..` and `.obsidian` in any case),
  or a segment that ends in `.` or a space;
- holds `\`, `:`, a C0 control character or DEL;
- has a nearest existing folder that resolves outside the vault, or is itself a symbolic link.

The agent checks this before it reads the content, runs a CLI command for the operation or changes a file.

Tests: `Tests/AgentCoreTests/ObsidianCliApplyPathTests.swift`.

## Base check

- The agent compares the hash of the local file with the base hash of the operation. When they differ, it reads no
  content, runs no CLI command and changes nothing. It reports `base_mismatch` with `local_sha256` and gives the
  local file to the change buffer, so notes gets the newer edit.
- An operation whose effect is already there is reported as `applied` without a CLI command. For a `rename` or a
  `move`, that means that the source is gone and the target has the `expected_sha256` or the base hash.

## How each kind is applied

| Kind | Action |
| --- | --- |
| `rename`, same folder and extension | `obsidian vault=<name> rename path=<old> name=<new name without extension>` |
| any other `rename`, `move` | `obsidian vault=<name> move path=<old> to=<new>` |
| `delete` | `obsidian vault=<name> delete path=<path>`, never with `permanent`, so the file goes to the trash |
| `create` | `obsidian vault=<name> create path=<path>`, then the atomic write of the bytes |
| `update` | the atomic write: a new file that is renamed over the old one, with no temporary file left |
| `set_property`, set | `property:set` with the name, the value and `type=number`, `type=checkbox` or `type=list`; a string has no type, and list items are joined with `, ` |
| `set_property`, remove | `property:remove` with the name |

- Obsidian itself updates the links for a rename and a move.
- An `applied` result holds the hash of the file after the change, or none for a delete.
- After `property:set` or `property:remove`, when the file still has the base hash, the agent waits once (0.5
  seconds) and reads the hash again, because Obsidian can write late.
- A `create` without a base that finds an empty file takes it as its own unfinished create. It writes the bytes
  without the CLI and reports `applied`.

Tests: `Tests/AgentCoreTests/ObsidianCliApplyResultTests.swift`, `Tests/AgentCoreTests/ObsidianCliApplyLocalTests.swift`,
`Tests/AgentCoreTests/ObsidianCliPropertyTests.swift`.

## Content and local errors

- The agent reads at most `length_bytes` and one byte. Content that is longer, or whose hash is not its digest,
  fails the operation with `notes.channel.refused`, and nothing changes. The digest check covers the value of a
  `set_property` too.
- An error of the content read ends the pass, and the operation stays in the queue.
- Any other local error, for example a folder at the path, fails the operation with `notes.channel.refused`, and
  the pass goes on with the next one.
- The agent has its own codes for `failed`: `export_agent.write.target_exists`,
  `export_agent.write.obsidian_failed`, `export_agent.write.invalid_property` and
  `export_agent.write.unsupported_operation`.

## Renames that rewrite links

- A `rename` or a `move` can list linking notes in `rewrites`. The agent checks the path and the base hash of each
  one before the CLI. One failed check refuses the whole group, and no CLI command runs.
- When the renamed file or a linking note does not have its base hash, the result is `base_mismatch` with the hash
  of the renamed file, and `rewrites` names every linking note as `base_mismatch` with its own hash. The files that
  differ go to the change buffer.
- After the CLI, the `applied` result lists the hash of each linking note. The agent first uploads the bytes of each
  note whose hash is not its `expected_sha256`.

Tests: `Tests/AgentCoreTests/ObsidianCliRewriteTests.swift`.

## Kept results

- The agent keeps each result until notes takes it, and sends the same result again on the next pass, also after a
  restart. It does not apply the operation again.

| Answer to the result | What the agent does |
| --- | --- |
| `200`, `404` `notes.device_operation.not_found` | the result is settled |
| `409` `notes.channel.bytes_missing` | uploads the missing bytes and sends the result again |
| `401`, `403`, `408`, `429`, a retryable fault, `5xx`, a network error | keeps the result |
| any other `4xx`, or bytes that changed before their upload | drops the result; the next pass applies again |

- The results are in `device-results.json` of the support directory, with the mode `0600` also during the write. The
  folder has `0700`, and no temporary file is left.
- A file that does not decode moves to `device-results.json.corrupt-<seconds>` with one log line, and the store
  starts empty. When a read fails for another reason, the next pass loads the file again.

Tests: `Tests/AgentCoreTests/ObsidianCliResendTests.swift`, `Tests/AgentCoreTests/ObsidianCliRestartTests.swift`,
`Tests/AgentCoreTests/DeviceResultStoreTests.swift`.
