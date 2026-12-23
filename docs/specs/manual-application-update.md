# Manual application update

How the user gets a new version. The agent only opens the release page.

- "Check for Updates…" in the status menu opens
  `https://github.com/po4yka/ratatoskr-export-agent/releases/latest` in the default browser, once per
  selection. That page holds the notarized ZIP and its checksum.
- Without that selection, no update-related request, browser window, download or timer exists.
- The agent never reads an update feed, polls for releases, downloads or installs code, or runs an updater
  process.
- The URL is compiled in. It never comes from archive data, configuration, a backend answer, a redirect
  or user text.
- Diagnostics shows the short version of the bundle. Without a readable version it says that the current
  version is unavailable. It never guesses a version and never claims that a newer release exists.
- When the system refuses to open the URL, the agent shows a generic alert that says how to try again. The
  alert holds no archive, path, credential or endpoint data.
