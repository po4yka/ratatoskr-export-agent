import Foundation

extension JournalEntry {
  /// An entry without a round comes from an older journal and is in the first round.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try values.decode(UUID.self, forKey: .id),
      fingerprint: try values.decode(ArchiveFingerprint.self, forKey: .fingerprint),
      idempotencyKey: try values.decode(String.self, forKey: .idempotencyKey),
      routing: try values.decode(ArchiveRouting.self, forKey: .routing),
      state: try values.decode(JournalState.self, forKey: .state),
      operationID: try values.decodeIfPresent(UUID.self, forKey: .operationID),
      uploadCheckpoint: try values.decodeIfPresent(UploadCheckpoint.self, forKey: .uploadCheckpoint),
      backendImport: try values.decodeIfPresent(BackendImportObservation.self, forKey: .backendImport),
      managedArchivePath: try values.decodeIfPresent(String.self, forKey: .managedArchivePath),
      round: try values.decodeIfPresent(Int.self, forKey: .round) ?? 1
    )
  }

  /// The user stopped the import in another client. An upload can learn it before a poll does.
  var isCancelledImport: Bool {
    backendImport?.presentation == .cancelled || isCancelledUpload
  }

  private var isCancelledUpload: Bool {
    state == .queued && uploadCheckpoint?.control == .failed && uploadCheckpoint?.failureReason == .importCancelled
  }

  /// The import ended without a result, so a new round cannot make a second import.
  var canSendAgain: Bool {
    guard [.queued, .uploaded, .confirmed].contains(state) else { return false }
    return isCancelledUpload || backendImport?.presentation.endedWithoutResult == true
  }

  /// The same archive at the start of its next round, or nil when this round has not ended without a result.
  var nextRound: JournalEntry? {
    canSendAgain ? inNextRound(checkpoint: nil) : nil
  }

  /// The next round of an upload whose operation is over, without the user. The count of such rounds goes on.
  func nextAutomaticRound(chunkSizeBytes: Int) -> JournalEntry? {
    guard state == .uploading, operationID != nil else { return nil }
    let count = (uploadCheckpoint?.automaticRounds ?? 0) + 1
    return inNextRound(checkpoint: UploadCheckpoint(chunkSizeBytes: chunkSizeBytes, automaticRounds: count))
  }

  func beginsRound(after previous: JournalEntry) -> Bool {
    if self == previous.nextRound { return true }
    guard let chunkSizeBytes = uploadCheckpoint?.chunkSizeBytes else { return false }
    return self == previous.nextAutomaticRound(chunkSizeBytes: chunkSizeBytes)
  }

  private func inNextRound(checkpoint: UploadCheckpoint?) -> JournalEntry {
    var next = self
    next.round += 1
    next.idempotencyKey = JournalIdentity.idempotencyKey(for: fingerprint, round: next.round)
    next.state = .queued
    next.operationID = nil
    next.uploadCheckpoint = checkpoint
    next.backendImport = nil
    return next
  }
}
