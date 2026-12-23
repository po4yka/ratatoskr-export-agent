# Shallow archive classification

How the agent finds the container and the likely provider of a file, only to route it. The provider services
decide on schema and completeness.

## Container

| Leading bytes | Container |
| --- | --- |
| `PK\x03\x04` | `zip` |
| `{` or `[` after optional whitespace | `json` |
| anything else, also an empty file | `unknown`, with no provider |

## Markers

| Provider | ZIP entry names | JSON keys |
| --- | --- | --- |
| `chatgpt` | top-level `conversations.json` and `user.json` | `title`, `mapping`, `current_node` |
| `claude` | top-level `conversations.json` and `users.json` | `chat_messages`, `uuid` |
| `instagram` | any entry under `your_instagram_activity/` | none |
| `threads` | any entry under `threads/` | none |

## Label

- All markers of exactly one provider give that provider with the confidence `strong`.
- Some markers of one provider only give that provider with `probable`.
- Markers of several providers, with none or more than one of them complete, give `unidentified` with
  `ambiguous`. The agent does not guess.
- No marker gives `unidentified` without a confidence. The container is still reported.
- An unknown or unidentified file is a normal result, not an error.
- The result lists the matched marker names. It never holds archive content.

## Bounds

- For a ZIP, the agent reads only entry names from the central directory. It looks for the directory in the
  last 65,536 bytes and reads at most 8 MiB and 65,536 entries. When the directory is outside these bounds, the
  file is an unidentified ZIP.
- For JSON, the agent reads the first 65,536 bytes and collects at most 64 keys of the root object, or of the
  objects in a root array. Deeper levels are not needed and not used.
- The agent never decompresses an entry, and the size of the file does not change these bounds.
