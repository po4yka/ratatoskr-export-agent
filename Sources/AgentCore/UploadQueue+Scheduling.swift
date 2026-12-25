import Foundation

/// One run of the scheduler. Its time goes on with the clock, because a pass can take hours.
struct UploadPass: Sendable {
  let number: Int
  let startedAt: Date
  let clockStart: Duration
}

extension UploadQueue {
  /// Starts a pass and returns at once, so that a long upload does not hold the other work of the runtime.
  public func startPass(now: Date = Date()) {
    Task { _ = await self.runEligible(now: now) }
  }

  /// Uploads every eligible entry to its end. An entry that finds no free slot starts when a slot gets free. A pass
  /// that begins meanwhile uses the free slots only and never takes an entry that already runs.
  @discardableResult
  public func runEligible(now: Date = Date()) async -> UploadQueueStatus {
    writeUnsavedAgain()
    passCount += 1
    let pass = UploadPass(number: passCount, startedAt: now, clockStart: limiter.clock.now())
    let eligibleCount = journal.entries.filter { isEligible($0, at: now) }.count
    await withTaskGroup(of: Void.self) { group in
      for _ in 0 ..< min(limiter.maximumActive, eligibleCount) {
        group.addTask { await self.work(in: pass) }
      }
    }
    let status = currentStatus(now: time(in: pass))
    publish(status)
    return status
  }

  private func work(in pass: UploadPass) async {
    while let transfer = startNext(in: pass) { await transfer.value }
  }

  private func time(in pass: UploadPass) -> Date {
    let elapsed = limiter.clock.now() - pass.clockStart
    return pass.startedAt.addingTimeInterval(elapsed / .seconds(1))
  }

  /// Takes a slot and an entry in one step, with no suspension between the check and the change of the journal.
  private func startNext(in pass: UploadPass) -> Task<Void, Never>? {
    guard interruptions.isEmpty, running.count < limiter.maximumActive else { return nil }
    let now = time(in: pass)
    for entry in journal.entries where lastPass[entry.id, default: 0] < pass.number && isEligible(entry, at: now) {
      lastPass[entry.id] = pass.number
      do {
        _ = try journal.advance(entryID: entry.id, to: .uploading)
        unsaved[entry.id] = nil
      } catch {
        unsaved[entry.id] = entry.uploadCheckpoint ?? UploadCheckpoint(chunkSizeBytes: chunkSize)
        continue
      }
      let transfer = Task { await self.process(entry, in: pass) }
      running[entry.id] = transfer
      publishStatus()
      return transfer
    }
    return nil
  }

  private func process(_ entry: JournalEntry, in pass: UploadPass) async {
    do {
      try await transfer(entry)
    } catch BlobReceiptTransportError.operationEnded {
      await goOnAfterEnd(entryID: entry.id, now: { self.time(in: pass) })
    } catch {
      recordFailure(entryID: entry.id, error: error, now: time(in: pass))
      await recordEndedOperation(entryID: entry.id, now: time(in: pass))
    }
    running[entry.id] = nil
    requestedControls[entry.id] = nil
    publishStatus()
  }

  private func transfer(_ entry: JournalEntry) async throws {
    if let operationTransport {
      let operationID = try await operation(for: entry, transport: operationTransport)
      try await send(entry, through: OperationReceiptTransport(
        provider: entry.routing.provider, operationID: operationID, transport: operationTransport
      ))
    } else if let blobTransport {
      try await send(entry, through: blobTransport)
    }
    try save { try journal.advance(entryID: entry.id, to: .uploaded) }
  }

  private func operation(
    for entry: JournalEntry, transport: any PlatformArchiveOperationTransport
  ) async throws -> UUID {
    if let existing = entry.operationID { return existing }
    let prepared = try await transport.prepare(
      provider: entry.routing.provider, fingerprint: entry.fingerprint, idempotencyKey: entry.idempotencyKey
    )
    try save { try journal.bindBackendOperation(entryID: entry.id, operationID: prepared.operationID) }
    return prepared.operationID
  }

  private func send(_ entry: JournalEntry, through transport: any BlobReceiptTransport) async throws {
    guard let path = entry.managedArchivePath else { throw LocalJournalError.missingEntry }
    let session = entry.uploadCheckpoint.flatMap { checkpoint in
      checkpoint.resumptionToken.map {
        BlobUploadSession(token: $0, chunkSizeBytes: checkpoint.chunkSizeBytes)
      }
    }
    _ = try await ResumableArchiveUploader(chunkSize: openChunkSize(for: entry)).upload(
      archiveURL: URL(filePath: path), fingerprint: entry.fingerprint, mediaType: "application/zip",
      idempotencyKey: openIdempotencyKey(for: entry), checkpoint: session, transport: transport,
      didOpenSession: { session in
        try await self.persistAcknowledgement(entryID: entry.id, session: session, indices: [])
      },
      didAcknowledge: { session, indices in
        try await self.persistAcknowledgement(entryID: entry.id, session: session, indices: indices)
      },
      admitChunk: { bytes in try await self.limiter.admit(bytes: bytes) }
    )
  }

  func persistAcknowledgement(
    entryID: UUID,
    session: BlobUploadSession,
    indices: Set<Int>
  ) throws {
    guard let previous = journal.entries.first(where: { $0.id == entryID }) else {
      throw LocalJournalError.missingEntry
    }
    var next = previous.uploadCheckpoint ?? UploadCheckpoint(chunkSizeBytes: session.chunkSizeBytes)
    next.resumptionToken = session.token
    next.chunkSizeBytes = session.chunkSizeBytes
    next.failureReason = nil
    // The failure count is of consecutive failures: a chunk the receiver took is progress. A bare status answer
    // that repeats what is already stored is not, or a permanently failing chunk upload would never run out.
    if indices.count > next.acknowledgedIndices.count {
      next.attemptCount = 0
      next.automaticRounds = nil
    }
    next.acknowledgedIndices = indices
    try save { try journal.checkpoint(entryID: entryID, upload: next) }
    publishStatus()
  }
}
