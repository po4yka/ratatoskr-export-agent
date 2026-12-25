import Foundation

/// The durable lifecycle of one locally preserved archive.
public enum JournalState: String, Codable, CaseIterable, Sendable {
  case discovered
  case archived
  case hashed
  case queued
  case uploading
  case uploaded
  case confirmed
}

/// Non-secret receipt-session facts required to resume an interrupted transfer.
public struct UploadCheckpoint: Codable, Equatable, Sendable {
  public enum Control: String, Codable, Sendable {
    case active
    case paused
    case cancelled
    case failed
  }

  /// Why the queue stopped retrying an entry on its own, or what an active entry waits for. Absent for a failure that
  /// has no further detail.
  public enum FailureReason: String, Codable, Sendable {
    case retriesExhausted = "retries_exhausted"
    case sessionExpired = "session_expired"
    /// The only reason that an active entry can have, too: the retries go on.
    case serverStorageFull = "server_storage_full"
    /// The user stopped the import in another client. Only Send Again goes on from here.
    case importCancelled = "import_cancelled"
  }

  /// An opaque receiver token, absent until the digest-first session opens.
  public internal(set) var resumptionToken: String?
  public internal(set) var chunkSizeBytes: Int
  public internal(set) var acknowledgedIndices: Set<Int>
  public internal(set) var attemptCount: Int
  public internal(set) var nextRetryAt: Date?
  public internal(set) var control: Control
  /// How many times Platform dropped the session and the entry opened a new one.
  public internal(set) var sessionReopens: Int
  public internal(set) var failureReason: FailureReason?
  /// How many rounds in a row the agent began by itself and stored no chunk in. Absent for none.
  public internal(set) var automaticRounds: Int?

  public init(
    resumptionToken: String? = nil,
    chunkSizeBytes: Int,
    acknowledgedIndices: Set<Int> = [],
    attemptCount: Int = 0,
    nextRetryAt: Date? = nil,
    control: Control = .active,
    sessionReopens: Int = 0,
    failureReason: FailureReason? = nil,
    automaticRounds: Int? = nil
  ) {
    self.resumptionToken = resumptionToken
    self.chunkSizeBytes = chunkSizeBytes
    self.acknowledgedIndices = acknowledgedIndices
    self.attemptCount = attemptCount
    self.nextRetryAt = nextRetryAt
    self.control = control
    self.sessionReopens = sessionReopens
    self.failureReason = failureReason
    self.automaticRounds = automaticRounds
  }
}

/// Immutable routing evidence captured before an archive enters the durable queue.
public struct ArchiveRouting: Codable, Equatable, Sendable {
  public let provider: PlatformArchiveProvider
  public let classification: ArchiveClassification
  public let archivePolicy: FolderArchivePolicy

  public init(
    provider: PlatformArchiveProvider,
    classification: ArchiveClassification,
    archivePolicy: FolderArchivePolicy
  ) {
    self.provider = provider
    self.classification = classification
    self.archivePolicy = archivePolicy
  }
}

/// One live entry reconstructed from the local write-ahead journal.
public struct JournalEntry: Codable, Equatable, Sendable {
  public let id: UUID
  public let fingerprint: ArchiveFingerprint
  /// Which sending of the archive this is. The user starts each round after the first one.
  public internal(set) var round: Int
  public internal(set) var idempotencyKey: String
  public let routing: ArchiveRouting
  public internal(set) var state: JournalState
  /// The prepared Platform operation. Transfer may still be incomplete.
  public internal(set) var operationID: UUID?
  public internal(set) var uploadCheckpoint: UploadCheckpoint?
  /// The last verified Platform operation fact. It contains no backend diagnostic or archive content.
  public internal(set) var backendImport: BackendImportObservation?
  /// Agent-managed archive path. This local-only value is never sent or shown.
  public let managedArchivePath: String?

  enum CodingKeys: String, CodingKey {
    case id, fingerprint, round, idempotencyKey, routing, state
    case operationID, uploadCheckpoint, backendImport, managedArchivePath
  }

  public init(
    id: UUID,
    fingerprint: ArchiveFingerprint,
    idempotencyKey: String,
    routing: ArchiveRouting,
    state: JournalState,
    operationID: UUID? = nil,
    uploadCheckpoint: UploadCheckpoint? = nil,
    backendImport: BackendImportObservation? = nil,
    managedArchivePath: String? = nil,
    round: Int = 1
  ) {
    self.id = id
    self.fingerprint = fingerprint
    self.idempotencyKey = idempotencyKey
    self.routing = routing
    self.state = state
    self.operationID = operationID
    self.uploadCheckpoint = uploadCheckpoint
    self.backendImport = backendImport
    self.managedArchivePath = managedArchivePath
    self.round = round
  }
}

/// A journal cannot be trusted, so the agent must stop rather than guess.
public enum LocalJournalError: Error, Equatable, Sendable {
  case duplicateDigest(digestPrefix: String)
  case missingEntry
  case invalidTransition(from: JournalState, nextState: JournalState)
  case invalidFingerprint
  case invalidMaximumBytes
  case safeStop(JournalCorruption)
}

/// The non-sensitive reason recovery refused to interpret journal bytes.
public enum JournalCorruption: Equatable, Sendable {
  case malformedRecord
  case missingTrailingNewline
  case checksumMismatch
  case impossibleTransition
}

/// Test seam invoked after a transition reaches durable storage.
public typealias JournalDurabilityHook = @Sendable (JournalState) throws -> Void

extension JournalState {
  func allowsTransition(toward nextState: JournalState) -> Bool {
    switch (self, nextState) {
    case (.discovered, .archived), (.archived, .hashed), (.hashed, .queued),
         (.queued, .uploading), (.uploading, .uploaded), (.uploaded, .confirmed):
      true
    default:
      false
    }
  }
}
