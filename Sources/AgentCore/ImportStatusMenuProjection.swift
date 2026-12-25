import Foundation

/// Renders journal facts into privacy-safe per-archive menu rows.
public enum ImportStatusMenuProjection {
  /// Per-archive rows ordered by the local archive identity.
  public static func titles(entries: [JournalEntry]) -> [String] {
    entries.map(title(for:)).sorted()
  }

  /// The local id that tells the rows apart without a name or a digest.
  static func localID(of entry: JournalEntry) -> String {
    String(entry.id.uuidString.prefix(8)).lowercased()
  }

  private static func title(for entry: JournalEntry) -> String {
    let localID = Self.localID(of: entry)
    let ended = entry.backendImport?.presentation.endedWithoutResult == true
    if !ended, entry.state == .queued, let checkpoint = entry.uploadCheckpoint {
      if checkpoint.control == .failed { return "\(localID): \(failedUploadTitle(checkpoint.failureReason))" }
      if checkpoint.control == .active, checkpoint.failureReason == .serverStorageFull {
        return "\(localID): Waiting: the server has no room for this archive"
      }
    }
    if let observation = entry.backendImport {
      let state = backendTitle(observation.presentation)
      guard observation.observedAt != .distantPast else { return "\(localID): \(state)" }
      return "\(localID): \(state) — last known \(timestamp(observation.observedAt))"
    }
    return "\(localID): \(localTitle(entry.state))"
  }

  private static func failedUploadTitle(_ reason: UploadCheckpoint.FailureReason?) -> String {
    switch reason {
    case .retriesExhausted: "Upload failed (retries exhausted)"
    case .sessionExpired: "Upload failed (session expired)"
    case .serverStorageFull: "Upload failed (the server has no room for this archive)"
    case .importCancelled: "Import cancelled"
    case nil: "Upload failed"
    }
  }

  private static func localTitle(_ state: JournalState) -> String {
    switch state {
    case .discovered, .archived, .hashed, .queued, .confirmed:
      "Archived locally"
    case .uploading, .uploaded:
      "Uploading"
    }
  }

  private static func backendTitle(_ presentation: BackendImportPresentation) -> String {
    switch presentation {
    case .archived:
      "Archived locally"
    case .uploading:
      "Uploading"
    case .processing:
      "Processing"
    case .importedComplete:
      "Imported complete"
    case .importedWithGaps:
      "Imported with gaps"
    case .failed:
      "Import failed"
    case .cancelled:
      "Import cancelled"
    case .unverified:
      "Import status unverified"
    }
  }

  private static func timestamp(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.string(from: date)
  }
}
