import Foundation

/// The journal refused a write during a transfer.
struct UploadStateNotSaved: Error {}

extension UploadQueue {
  func recordFailure(entryID: UUID, error: Error, now: Date) {
    guard let current = journal.entries.first(where: { $0.id == entryID }),
          current.state == .uploading else { return }
    let checkpoint = current.uploadCheckpoint ?? UploadCheckpoint(chunkSizeBytes: chunkSize)
    var next = retryCheckpoint(for: Task.isCancelled ? interruption(of: error) : error, from: checkpoint, at: now)
    if let control = requestedControls[entryID] {
      next.control = control
      next.failureReason = nil
    }
    do {
      _ = try journal.deferRetry(entryID: entryID, upload: next)
      unsaved[entryID] = nil
    } catch {
      unsaved[entryID] = next
    }
  }

  /// Keeps a failed journal write apart from a failed transfer: the archive and the receiver are fine, so the entry
  /// retries with backoff and does not fail for good.
  func save(_ write: () throws -> JournalEntry) throws {
    do { _ = try write() } catch { throw UploadStateNotSaved() }
  }

  /// Brings back every entry whose last write failed. An entry that is still `uploading` here has no transfer.
  func writeUnsavedAgain() {
    for (entryID, checkpoint) in unsaved where running[entryID] == nil {
      let entry = journal.entries.first { $0.id == entryID }
      do {
        switch entry?.state {
        case .uploading: _ = try journal.deferRetry(entryID: entryID, upload: checkpoint)
        // Nothing is lost here. The same value proves that the journal takes writes again.
        case .queued: _ = try journal.checkpoint(entryID: entryID, upload: entry?.uploadCheckpoint)
        default: break
        }
        unsaved[entryID] = nil
      } catch { continue }
    }
  }

  /// A cancelled request looks like a lost connection. The agent stopped it itself, so it is not a failed attempt.
  private func interruption(of error: Error) -> Error {
    switch error {
    case BlobReceiptTransportError.unavailable, PlatformDeviceTransportError.unavailable: CancellationError()
    default: error
    }
  }

  func retryCheckpoint(for error: Error, from checkpoint: UploadCheckpoint, at now: Date) -> UploadCheckpoint {
    var next = checkpoint
    switch error {
    case BlobReceiptTransportError.unavailable, PlatformDeviceTransportError.unavailable, is UploadStateNotSaved:
      return retryCheckpoint(from: checkpoint, at: now)
    case let BlobReceiptTransportError.retryAfter(retryAfter):
      return retryCheckpoint(from: checkpoint, at: now, retryAfter: retryAfter)
    case let BlobReceiptTransportError.storageFull(retryAfter):
      return retryCheckpoint(from: checkpoint, at: now, retryAfter: retryAfter, reason: .serverStorageFull)
    case BlobReceiptTransportError.expiredSession:
      return reopenCheckpoint(from: checkpoint, at: now)
    case BlobReceiptTransportError.importCancelled:
      next.control = .failed
      next.failureReason = .importCancelled
      next.nextRetryAt = nil
    case is CancellationError:
      next.nextRetryAt = now
    default:
      next.control = .failed
      next.nextRetryAt = nil
    }
    return next
  }

  func retryCheckpoint(
    from checkpoint: UploadCheckpoint,
    at now: Date,
    retryAfter: TimeInterval? = nil,
    reason: UploadCheckpoint.FailureReason? = nil
  ) -> UploadCheckpoint {
    var next = checkpoint
    next.attemptCount += 1
    next.failureReason = reason
    if next.attemptCount > retryPolicy.maximumAttempts {
      next.control = .failed
      next.failureReason = reason ?? .retriesExhausted
      next.nextRetryAt = nil
    } else {
      next.nextRetryAt = retryPolicy.nextEligible(at: now, attempt: next.attemptCount, retryAfter: retryAfter)
    }
    return next
  }

  /// Platform dropped the session (404 on status, chunk or finalize): forget the token and the acknowledged chunks so
  /// the next run opens a new session, at most `maxSessionReopens` times per entry (XR-021 CONTRACTS.md R5-05 rule 2).
  func reopenCheckpoint(from checkpoint: UploadCheckpoint, at now: Date) -> UploadCheckpoint {
    var next = checkpoint
    next.resumptionToken = nil
    next.acknowledgedIndices = []
    next.chunkSizeBytes = chunkSize
    next.sessionReopens += 1
    next.attemptCount += 1
    if next.sessionReopens > maxSessionReopens {
      next.control = .failed
      next.failureReason = .sessionExpired
      next.nextRetryAt = nil
    } else {
      next.nextRetryAt = retryPolicy.nextEligible(at: now, attempt: next.attemptCount)
    }
    return next
  }

  /// The idempotency key of the next session open: the journal key for the first session, a distinct key per reopen
  /// so Platform mints a new session instead of replaying the dead one.
  func openIdempotencyKey(for entry: JournalEntry) -> String {
    let reopens = entry.uploadCheckpoint?.sessionReopens ?? 0
    return reopens == 0 ? entry.idempotencyKey : "\(entry.idempotencyKey)/session-\(reopens)"
  }

  /// The chunk size of the next session open. Platform may have the session of an open whose answer was lost, and it
  /// refuses another size for that session, so an entry with an operation repeats the size that it stored.
  func openChunkSize(for entry: JournalEntry) -> Int {
    guard entry.operationID != nil, let checkpoint = entry.uploadCheckpoint else { return chunkSize }
    return checkpoint.chunkSizeBytes
  }

  func ensureCheckpoint(entryID: UUID, now: Date) throws {
    guard let entry = journal.entries.first(where: { $0.id == entryID }) else {
      throw LocalJournalError.missingEntry
    }
    guard entry.state == .queued else {
      throw LocalJournalError.invalidTransition(from: entry.state, nextState: entry.state)
    }
    guard entry.uploadCheckpoint == nil else { return }
    _ = try journal.checkpoint(
      entryID: entryID,
      upload: UploadCheckpoint(chunkSizeBytes: chunkSize, nextRetryAt: now)
    )
  }

  func isEligible(_ entry: JournalEntry, at now: Date) -> Bool {
    guard entry.state == .queued, let path = entry.managedArchivePath, !path.isEmpty else {
      return false
    }
    // A returned operation ID is a durable recovery key. Do not create or send a second upload
    // while its authoritative Platform result can still be polled.
    guard entry.backendImport?.presentation.isTerminal != true else { return false }
    guard (entry.uploadCheckpoint?.control ?? .active) == .active else { return false }
    return (entry.uploadCheckpoint?.nextRetryAt ?? .distantPast) <= now
  }
}
