# Vault mode

What the agent sends to `ratatoskr-notes` about a watched Obsidian vault on the `cli` channel. The wire format is
shared with the plugin (`docs/specs/notes-device-channels.md` of `ratatoskr-workspace`). Connections, retries
and the menu are in the [README](../../README.md#obsidian-vaults-the-cli-channel).

## Indexed files

- The agent indexes regular files of at most 64 MiB by their NFC path relative to the vault. It ignores symbolic
  links and any path with a segment that starts with `.`.

## Renames outside Obsidian

- A delete and a create of two different paths with the same SHA-256 within 3 seconds, in either order, become
  one `renamed` change with the old path.
- A delete or a create without a partner is sent as it is after 3 seconds. The same path deleted and created again
  in that time is one `updated` change.
- The agent asks the Obsidian CLI once per scan batch (`obsidian vault=<name> files`). When Obsidian still lists
  both paths, the pair is not a rename, and the delete and the create go out separately.
- When the CLI is not installed, does not answer within 2 seconds, or does not list the new path, the hash pair
  decides alone. The agent then does not ask again for 60 seconds.

## Change batches

- A batch holds at most 256 changes in sequence order. The 257th starts the next batch.
- Each change holds `sequence`, `kind` (`created`, `updated`, `renamed`, `deleted`) and the NFC `path`. A
  `renamed` change also holds `previous_path`. Every kind except `deleted` holds `sha256` and `length_bytes`. There
  are no other keys.

## Manifest

- The manifest `{"entries":[...]}` holds one entry per indexed file in path order: the NFC `path`, `sha256` and
  `length_bytes`. An empty file is an entry with length 0.

Tests: `Tests/AgentCoreTests/VaultWatcherTests.swift`, `Tests/AgentCoreTests/ObsidianCLIRenameCheckTests.swift`,
`Tests/AgentCoreTests/VaultChangeBatchTests.swift`, `Tests/AgentCoreTests/VaultManifestTests.swift`.
