import Foundation

extension LocalArchiveJournal {
  @discardableResult
  public func discover(
    fingerprint: ArchiveFingerprint,
    routing: ArchiveRouting,
    managedArchiveURL: URL? = nil
  ) throws -> JournalEntry {
    lock.lock()
    defer { lock.unlock() }
    guard JournalIdentity.isValid(fingerprint) else { throw LocalJournalError.invalidFingerprint }
    guard !projection.values.contains(where: { $0.fingerprint == fingerprint }) else {
      throw LocalJournalError.duplicateDigest(digestPrefix: String(fingerprint.sha256Hex.prefix(12)))
    }
    let entry = JournalEntry(
      id: UUID(), fingerprint: fingerprint,
      idempotencyKey: JournalIdentity.idempotencyKey(for: fingerprint),
      routing: routing, state: .discovered, managedArchivePath: managedArchiveURL?.path
    )
    try persist(.transition(entry))
    projection[entry.id] = entry
    try compactIfNeeded()
    return entry
  }

  @discardableResult
  public func advance(entryID: UUID, to state: JournalState) throws -> JournalEntry {
    lock.lock()
    defer { lock.unlock() }
    guard let previous = projection[entryID] else { throw LocalJournalError.missingEntry }
    guard previous.state.allowsTransition(toward: state) else {
      throw LocalJournalError.invalidTransition(from: previous.state, nextState: state)
    }
    var entry = previous
    entry.state = state
    try persist(.transition(entry))
    projection[entry.id] = entry
    try compactIfNeeded()
    return entry
  }

  @discardableResult
  public func checkpoint(entryID: UUID, upload: UploadCheckpoint?) throws -> JournalEntry {
    lock.lock()
    defer { lock.unlock() }
    guard let previous = projection[entryID] else { throw LocalJournalError.missingEntry }
    guard previous.state == .queued || previous.state == .uploading else {
      throw LocalJournalError.invalidTransition(from: previous.state, nextState: previous.state)
    }
    var entry = previous
    entry.uploadCheckpoint = upload
    try persist(.checkpoint(entry))
    projection[entry.id] = entry
    try compactIfNeeded()
    return entry
  }

  /// Starts the next round of an entry whose import ended without a result.
  @discardableResult
  func beginNextRound(entryID: UUID) throws -> JournalEntry {
    try beginRound(entryID: entryID) { $0.nextRound }
  }

  /// Starts the next round of a running upload whose operation is over. One record, so a crash leaves no half of it.
  @discardableResult
  func beginAutomaticRound(entryID: UUID, chunkSizeBytes: Int) throws -> JournalEntry {
    try beginRound(entryID: entryID) { $0.nextAutomaticRound(chunkSizeBytes: chunkSizeBytes) }
  }

  private func beginRound(entryID: UUID, next: (JournalEntry) -> JournalEntry?) throws -> JournalEntry {
    lock.lock()
    defer { lock.unlock() }
    guard let previous = projection[entryID] else { throw LocalJournalError.missingEntry }
    guard let entry = next(previous) else {
      throw LocalJournalError.invalidTransition(from: previous.state, nextState: .queued)
    }
    try persist(.newRound(entry))
    projection[entry.id] = entry
    try compactIfNeeded()
    return entry
  }
}
