# Application shell

How the agent process starts and what it shows. The user sees it as a menu-bar application, and CI
sees it as the `--smoke` launch.

## Normal launch

- The agent runs with the accessory activation policy: no Dock presence, no main window. It installs
  one status-bar item.
- Settings offers pairing with an HTTPS origin, pairing again, unpairing, the authorized folders, and
  launch at login, which the user turns on and off.
- Settings and the menu act on the one shared runtime. They keep no state copy of their own.
- After a relaunch, settings show the non-secret paired identity and the authorized folders, and the
  runtime resumes the durable work.

## Command line

- `--smoke` is the only argument. Any other argument prints
  `usage: RatatoskrExportAgent [--smoke]` to standard error and exits with code 2.
- `--smoke` runs the real startup path. It exits with code 0 one second after the status item is
  installed, and with code 1 when the item is missing.
- A smoke launch is offline. It does not pair, open a session, start upload work, or contact Platform
  or any other host.
