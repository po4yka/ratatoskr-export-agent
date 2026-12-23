# macOS distribution

What the released application contains and which checks it must pass before anyone calls it notarized.
The commands and the owner's steps are in [DISTRIBUTION.md](../DISTRIBUTION.md).

## Bundle

- The bundle is `Ratatoskr Export Agent.app` with the identifier `com.po4yka.ratatoskr.export-agent`, the
  accessory presentation (`LSUIElement`) and macOS 14.0 as the minimum.
- The short version (two or three numeric parts) and the build version (a positive integer) come from the
  command. Without valid values, packaging stops before it creates a bundle.

## Sandbox

- The application has exactly three entitlements: App Sandbox, outbound network client, and read/write
  access to files that the user selects.
- The check rejects and names any other entitlement. That covers inbound network, Downloads, the home
  directory, temporary exceptions, executable write, automation, microphone, camera, location, contacts,
  application groups, Keychain access groups, debug and hardened-runtime exceptions.
- The application keeps access only to folders that the user picked in the system panel. It cannot read an
  unselected folder beside them. A stale or denied bookmark makes the folder unavailable until the user
  picks it again, as [security-scoped-folder-access.md](security-scoped-folder-access.md) describes.

## Signature

- A release is signed with the owner's Developer ID Application identity, a secure timestamp, the
  hardened runtime and the committed entitlements.
- The check refuses a bundle that is unsigned, ad hoc, signed for Apple Development or the Mac App Store,
  or that holds `get-task-allow`. Such a bundle is never called signed or release-ready.

## Notarization

- The pipeline submits the signed archive with `notarytool`, requires the status `Accepted`, staples the
  ticket, validates it, runs the Gatekeeper assessment and packs the stapled application again.
- Any failure stops the pipeline, and no artifact is called notarized.

## Owner credentials

- The credentials come only from CI secrets. When some are missing, the workflow stops before signing and
  lists every missing name. It never prints a value.
- The certificate and the keys exist only in temporary files of the runner and in an ephemeral Keychain.
  Both are removed when the script ends, also after a failure.
- The repository, logs, artifacts, command-line options and diagnostics never hold certificate bytes,
  certificate passwords or notarization key bytes.

## Release

- The owner starts the workflow with an explicit version, the exact source commit and an existing
  annotated tag `v<version>`.
- The GitHub Release holds the final ZIP and its SHA-256 file. It is created only after the source, tag,
  signature, notarization, stapling, Gatekeeper and checksum checks pass. After any failure, no release
  or asset is created or replaced.
- An existing release for the tag stops the workflow. Only the final job can write to the repository.

## Clean-machine acceptance

- `scripts/distribution/clean-machine-acceptance.sh` checks a downloaded artifact and prints the manual
  steps: Gatekeeper, first launch, folder authorization, pairing, Keychain restoration, interrupted
  resume, terminal status, manual update and rollback. It never bypasses a platform check.
- Local tests check only that script and the workflow. Without a notarized artifact and a separate Mac,
  the acceptance is not done.
