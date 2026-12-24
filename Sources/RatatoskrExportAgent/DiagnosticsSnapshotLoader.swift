import AgentCore
import Foundation

struct DiagnosticsSnapshotContext {
  let snapshot: OperationalDiagnosticsSnapshot
  let entries: [JournalEntry]
}

@MainActor
enum DiagnosticsSnapshotLoader {
  static func load(
    notificationAuthorization: ImportNotificationAuthorization
  ) -> OperationalDiagnosticsSnapshot {
    loadContext(notificationAuthorization: notificationAuthorization).snapshot
  }

  /// Reads the journal that the agent has open, or the file when the agent could not start. Never writes it.
  static func loadContext(
    notificationAuthorization: ImportNotificationAuthorization,
    journal: LocalArchiveJournal? = nil,
    applicationSupportDirectory suppliedDirectory: URL? = nil
  ) -> DiagnosticsSnapshotContext {
    let directory = suppliedDirectory ?? applicationSupportDirectory()
    let registry = try? WatchedFolderRegistry(
      preferencesStore: FileFolderPreferencesStore(
        fileURL: directory.appendingPathComponent("folder-preferences.json")
      ),
      bookmarkStore: SecurityScopedBookmarkStore()
    )
    let folderAccess = registry?.folders.map { registry?.accessState(for: $0.id) ?? .denied } ?? []
    let journalContext = journalDiagnostics(
      of: journal,
      at: directory.appending(path: "ExportAgent/archive-journal.jsonl")
    )
    let snapshot = OperationalDiagnosticsAssembler.assemble(
      folderAccess: folderAccess,
      notificationAuthorization: notificationAuthorization,
      diskSpace: FileManagerDiskSpaceProbe().availableSpace(at: directory),
      journalHealth: journalContext.diagnostics.health,
      queueStatus: journalContext.diagnostics.queueStatus,
      folderAccessAvailable: registry != nil,
      applicationShortVersion: ApplicationUpdatePolicy.currentVersion()
    )
    return DiagnosticsSnapshotContext(snapshot: snapshot, entries: journalContext.entries)
  }

  private static func journalDiagnostics(
    of openJournal: LocalArchiveJournal?,
    at url: URL
  ) -> (diagnostics: LocalJournalDiagnostics, entries: [JournalEntry]) {
    do {
      let entries = try openJournal?.entries ?? LocalArchiveJournal.readEntries(at: url)
      return (LocalJournalDiagnostics(entries: entries), entries)
    } catch {
      return (LocalJournalDiagnostics(openFailure: error), [])
    }
  }

  private static func applicationSupportDirectory() -> URL {
    let root =
      FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first ?? FileManager.default.temporaryDirectory
    let directory = root.appendingPathComponent("Ratatoskr", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }
}
