import Foundation

extension UploadQueue {
  /// Asks Platform once how the operation of an upload stands that failed for good. A refusal alone does not tell it: a
  /// `4xx` can also come from an operation that still waits. Without a clear end, the user keeps Retry Now.
  func recordEndedOperation(entryID: UUID, now: Date) async {
    guard let operations, let entry = journal.entries.first(where: { $0.id == entryID }), entry.state == .queued,
          entry.uploadCheckpoint?.control == .failed, !entry.canSendAgain, let operationID = entry.operationID,
          let fact = await operationFact(operationID, from: operations), fact.presentation.endedWithoutResult
    else { return }
    record(fact, of: operationID, entryID: entryID, now: now)
  }

  /// Platform opened no session because the operation is over. How it ended decides how the archive goes on.
  func goOnAfterEnd(entryID: UUID, now: () -> Date) async {
    guard let operations, let entry = journal.entries.first(where: { $0.id == entryID }),
          let operationID = entry.operationID, let fact = await operationFact(operationID, from: operations),
          fact.presentation.isTerminal, requestedControls[entryID] == nil
    else {
      // Without a clear end the entry waits and asks again. A pause or a cancel of the user goes first.
      return recordFailure(entryID: entryID, error: BlobReceiptTransportError.unavailable, now: now())
    }
    do {
      if !fact.presentation.endedWithoutResult {
        // Platform has the archive, and only the answer to finalize was lost.
        try save { try journal.advance(entryID: entryID, to: .uploaded) }
      } else if fact.wentStale, mayBeginRound(entry) {
        return try save { try journal.beginAutomaticRound(entryID: entryID, chunkSizeBytes: chunkSize) }
      } else {
        recordFailure(entryID: entryID, error: BlobReceiptTransportError.operationEnded, now: now())
      }
      record(fact, of: operationID, entryID: entryID, now: now())
    } catch {
      recordFailure(entryID: entryID, error: error, now: now())
    }
  }

  /// A stored chunk does not start the count again. The next round begins at the first chunk, so an archive that is too
  /// slow for one session would go out again and again without an end.
  private func mayBeginRound(_ entry: JournalEntry) -> Bool {
    guard let path = entry.managedArchivePath, FileManager.default.fileExists(atPath: path) else { return false }
    return (entry.uploadCheckpoint?.automaticRounds ?? 0) < maxSessionReopens
  }

  private func operationFact(
    _ operationID: UUID, from operations: any BackendOperationPolling
  ) async -> BackendImportOperationFact? {
    guard let data = try? await operations.fetchOperation(operationID) else { return nil }
    return try? BackendImportStatusMapper.fact(from: data)
  }

  private func record(_ fact: BackendImportOperationFact, of operationID: UUID, entryID: UUID, now: Date) {
    _ = try? journal.recordBackendObservation(
      entryID: entryID, operationID: operationID, presentation: fact.presentation,
      observedAt: now, backendUpdatedAt: fact.backendUpdatedAt
    )
  }
}
