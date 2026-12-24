import Foundation

/// Why the agent itself holds every upload. The holds are independent: uploads go on when the last one ends.
public enum UploadInterruption: Hashable, Sendable {
  case sleep
  case networkLoss
  case shutdown
}

public extension UploadQueue {
  /// Stops every running upload and starts no other one until `resume`. It returns when all of them are back in the
  /// queue with their checkpoints. An interruption is not a failed attempt.
  func interrupt(_ reason: UploadInterruption) async {
    interruptions.insert(reason)
    let transfers = Array(running.values)
    transfers.forEach { $0.cancel() }
    for transfer in transfers { await transfer.value }
  }

  /// Ends one hold. The next pass starts the uploads again.
  func resume(_ reason: UploadInterruption) {
    interruptions.remove(reason)
  }

  func pause(entryID: UUID, now: Date = Date()) async throws {
    try await apply(.paused, to: entryID, now: now)
  }

  func cancel(entryID: UUID, now: Date = Date()) async throws {
    try await apply(.cancelled, to: entryID, now: now)
  }

  func retryNow(entryID: UUID, now: Date = Date()) throws {
    try control(.active, entryID: entryID, now: now)
  }
}

extension UploadQueue {
  /// Stops the transfer of a running entry first. When the receiver was faster and has the archive, it throws.
  private func apply(_ control: UploadCheckpoint.Control, to entryID: UUID, now: Date) async throws {
    guard let transfer = running[entryID] else {
      return try self.control(control, entryID: entryID, now: now)
    }
    requestedControls[entryID] = control
    transfer.cancel()
    await transfer.value
    guard let entry = journal.entries.first(where: { $0.id == entryID }) else { throw LocalJournalError.missingEntry }
    guard entry.state == .queued, entry.uploadCheckpoint?.control == control else {
      throw LocalJournalError.invalidTransition(from: entry.state, nextState: .queued)
    }
  }

  private func control(_ control: UploadCheckpoint.Control, entryID: UUID, now: Date) throws {
    try ensureCheckpoint(entryID: entryID, now: now)
    _ = try journal.controlRetry(entryID: entryID, control: control, now: now)
    publishStatus()
  }
}
