import Foundation

public enum SendAgainError: Error, Equatable, Sendable {
  /// The import goes on or gave a result, so a new round could make a second import.
  case notEnded
  /// The managed copy of the archive is gone.
  case archiveMissing
}

public extension UploadQueue {
  /// Starts a new round of an archive whose import ended without a result: a new key, and so a new operation. Only the
  /// user calls it. The next pass sends the archive.
  func sendAgain(entryID: UUID) throws {
    guard let entry = journal.entries.first(where: { $0.id == entryID }), entry.canSendAgain else {
      throw SendAgainError.notEnded
    }
    guard let path = entry.managedArchivePath, FileManager.default.fileExists(atPath: path) else {
      throw SendAgainError.archiveMissing
    }
    _ = try journal.beginNextRound(entryID: entryID)
    publishStatus()
  }
}
