import Foundation

public enum SendAgainError: Error, Equatable, Sendable {
  /// The import goes on or gave a result, so a new round could make a second import.
  case notEnded
  /// The managed copy of the archive is gone.
  case archiveMissing
}

public extension UploadQueue {
  func sendAgain(entryID _: UUID) throws {
    throw SendAgainError.notEnded
  }
}
