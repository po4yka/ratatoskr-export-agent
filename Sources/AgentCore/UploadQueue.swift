import Foundation

/// Durable scheduler over journal entries; transfer state is never kept only
/// in memory and every receiver acknowledgement is checkpointed first.
public actor UploadQueue {
  let journal: LocalArchiveJournal
  let blobTransport: (any BlobReceiptTransport)?
  let operationTransport: (any PlatformArchiveOperationTransport)?
  /// Tells how the operation of a refused upload ended.
  let operations: (any BackendOperationPolling)?
  let retryPolicy: UploadRetryPolicy
  let limiter: UploadAdmissionLimiter
  let chunkSize: Int
  let maxSessionReopens: Int
  /// The transfer of each entry that has an upload slot. It is the only thing that keeps an entry in `uploading`.
  var running: [UUID: Task<Void, Never>] = [:]
  /// What the user asked for while the transfer ran; it decides the state in which the entry returns to the queue.
  var requestedControls: [UUID: UploadCheckpoint.Control] = [:]
  var interruptions: Set<UploadInterruption> = []
  var passCount = 0
  /// The last pass that tried an entry, so that one pass never tries an entry twice.
  var lastPass: [UUID: Int] = [:]
  /// The checkpoint of each entry whose last journal write failed. The queue writes it again before the next pass.
  var unsaved: [UUID: UploadCheckpoint] = [:]
  var statusContinuations: [UUID: AsyncStream<UploadQueueStatus>.Continuation] = [:]

  public init(
    journal: LocalArchiveJournal,
    transport: any BlobReceiptTransport,
    retryPolicy: UploadRetryPolicy,
    limiter: UploadAdmissionLimiter,
    chunkSize: Int
  ) {
    self.journal = journal
    blobTransport = transport
    operationTransport = nil
    operations = nil
    self.retryPolicy = retryPolicy
    self.limiter = limiter
    self.chunkSize = chunkSize
    maxSessionReopens = AgentConfiguration.defaultMaxSessionReopens
  }

  /// Uses the validated version-1 transfer caps as the sole queue budget.
  public init(
    journal: LocalArchiveJournal,
    transport: any BlobReceiptTransport,
    configuration: AgentConfiguration,
    retryPolicy: UploadRetryPolicy = UploadRetryPolicy(),
    clock: UploadClock = .continuous
  ) {
    self.journal = journal
    blobTransport = transport
    operationTransport = nil
    operations = nil
    self.retryPolicy = retryPolicy
    limiter = UploadAdmissionLimiter(
      maximumActive: configuration.maxConcurrentUploads,
      bytesPerSecond: configuration.maxUploadBytesPerSecond,
      clock: clock
    )
    chunkSize = configuration.uploadChunkBytes
    maxSessionReopens = configuration.maxSessionReopens
  }

  /// The production archive route: Platform creates and owns a pollable import operation before
  /// the managed archive copy is streamed. A queue configured this way never sends bytes through
  /// the generic blob receipt path.
  public init(
    journal: LocalArchiveJournal,
    operationTransport: any PlatformArchiveOperationTransport,
    operations: (any BackendOperationPolling)? = nil,
    configuration: AgentConfiguration,
    retryPolicy: UploadRetryPolicy = UploadRetryPolicy(),
    clock: UploadClock = .continuous
  ) {
    self.journal = journal
    blobTransport = nil
    self.operationTransport = operationTransport
    self.operations = operations
    self.retryPolicy = retryPolicy
    limiter = UploadAdmissionLimiter(
      maximumActive: configuration.maxConcurrentUploads,
      bytesPerSecond: configuration.maxUploadBytesPerSecond,
      clock: clock
    )
    chunkSize = configuration.uploadChunkBytes
    maxSessionReopens = configuration.maxSessionReopens
  }

  /// Returns the durable projection through the queue actor's isolation.
  public func entries() -> [JournalEntry] {
    journal.entries
  }

  public func status() -> UploadQueueStatus {
    currentStatus()
  }

  /// Emits only redacted journal projections; the UI never observes paths or
  /// receipt tokens directly.
  public func statusUpdates() -> AsyncStream<UploadQueueStatus> {
    let id = UUID()
    let initial = currentStatus()
    return AsyncStream { continuation in
      statusContinuations[id] = continuation
      continuation.yield(initial)
      continuation.onTermination = { [weak self] _ in
        Task { await self?.removeStatusContinuation(id) }
      }
    }
  }
}
