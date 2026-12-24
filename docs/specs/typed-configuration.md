# Configuration file

The optional JSON file `configuration.json` in the agent's support directory. Whoever edits it by hand sees
these rules.

## Fields

| Field | Rule | Default without a file |
| --- | --- | --- |
| `schemaVersion` | required, must be 1 | none |
| `backendBaseURL` | optional HTTPS origin | none |
| `maxArchiveBytes` | required, above 0 | 10 GiB |
| `maxConcurrentUploads` | required, at least 1 | 2 |
| `uploadChunkBytes` | required, 65,536 to 16 MiB; a new value applies to new sessions, see [Chunk size](resumable-archive-upload.md#chunk-size) | 4 MiB |
| `maxUploadBytesPerSecond` | required, 1 byte to 128 MiB, and not below `uploadChunkBytes` | 8 MiB |
| `maxArchiveStoreBytes` | optional, above 0 | 20 GiB, also when the file omits the field |
| `maxSessionReopens` | optional, 0 to 10; each reopen sends the archive again | 3, also when the file omits the field |

## Loading

- Without a file, loading succeeds with the defaults and no backend endpoint.
- A missing or different `schemaVersion` is an error that says that only version 1 is supported. There is no
  compatibility mapping.
- A field outside this table is an error that names the field.
- `backendBaseURL` must use `https` and have no user information, path, query or fragment. Plain `http` is
  refused and named in the error, also for `localhost`, `127.0.0.1` and `::1`.
- A value outside its rule is an error that names the field.
- Each of these errors names the file path and the reason and never holds the raw file content. A file that is
  not valid JSON, or that lacks a required field, also fails, but its error does not name the file.
