# Redacted support report

The JSON file that a user can save and send for support. It is made from the
[diagnostics snapshot](local-operational-diagnostics.md) and the journal.

## Default content

- The report has a closed schema. It holds the format name, the report time, the application version and
  build, the diagnostic states and counts, and one row per archive: local id, journal state, byte size,
  attempt count and the first 12 characters of the digest.
- It never holds free metadata, a filename, a filesystem path, archive content, a credential, an endpoint
  URL, a private backend error, a full digest or an opaque token.
- A source error becomes one of `permissionDenied`, `diskUnavailable`, `journalCorruption`,
  `authentication`, `network` or `unknown`. Its text is never copied into the report.
- A version or build value that is empty, longer than 64 characters or outside letters, digits, `.`, `-`
  and `_` is refused.

## Details of one item

- The report builder can add a filename, a text detail or a URL for one item, and only when the caller
  passes a selection of that field for that item. One selection never allows another field or item.
- Paths and credentials stay forbidden in a selected value too. A filename has at most 255 characters, a
  text detail and a URL at most 2048, and a URL must be `http` or `https` without user information.
- The Diagnostics window offers no such selection today, so every exported report has the default content.

## Export

- The user first sees the complete JSON and then chooses a place for the file. The file has exactly the
  bytes of the preview.
- The agent never uploads or sends the report. After a failed export, the window stays usable.
