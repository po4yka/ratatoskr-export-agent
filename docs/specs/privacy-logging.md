# Privacy in logs

What the agent writes to the log. `AgentLogger` is the redacting logger, and new log output must go through it.

- By default, each path and filename in a message becomes `<path>`: a path under `~/`, an absolute path
  with two or more components (its filename included), and a bare filename with an extension of letters.
- The redaction is the same at every level (`debug`, `info`).
- With the verbose option on, messages pass unchanged and paths are visible. Without it, redaction stays
  on.
- A message without such content is written exactly as it is.
- The patterns match only ASCII letters, digits, `.`, `_` and `-`. A path or filename with a space or another
  character stays visible in whole or in part.
- Today the application itself does not use `AgentLogger`. It logs two lines directly, about a vault state file or a
  result file that does not decode. They name only the agent's own moved file, without its folder.
