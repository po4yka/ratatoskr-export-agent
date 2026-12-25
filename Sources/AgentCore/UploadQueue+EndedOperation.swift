import Foundation

extension UploadQueue {
  /// Asks Platform once how the operation of an upload stands that failed for good. A refusal alone does not tell it: a
  /// `4xx` can also come from an operation that still waits. Without a clear end, the user keeps Retry Now.
  func recordEndedOperation(entryID: UUID, now: Date) async {
    guard let operations, let entry = journal.entries.first(where: { $0.id == entryID }), entry.state == .queued,
          entry.uploadCheckpoint?.control == .failed, !entry.canSendAgain, let operationID = entry.operationID,
          let data = try? await operations.fetchOperation(operationID),
          let fact = try? BackendImportStatusMapper.fact(from: data), fact.presentation.endedWithoutResult
    else { return }
    _ = try? journal.recordBackendObservation(
      entryID: entryID, operationID: operationID, presentation: fact.presentation,
      observedAt: now, backendUpdatedAt: fact.backendUpdatedAt
    )
  }
}
