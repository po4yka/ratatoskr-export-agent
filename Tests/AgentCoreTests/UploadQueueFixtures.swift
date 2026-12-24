import AgentCore
import CryptoKit
import Foundation
import XCTest

/// A clock that jumps to the end of each wait. While it holds, a wait ends only by cancellation.
final class ManualUploadClock: @unchecked Sendable {
  private let lock = NSLock()
  private var time = Duration.zero
  private var isHolding: Bool
  private var waitCount = 0
  private var observer: (@Sendable () -> Void)?

  init(holding: Bool = false) { isHolding = holding }

  var now: Duration { lock.withLock { time } }
  var waits: Int { lock.withLock { waitCount } }
  var clock: UploadClock {
    UploadClock(now: { self.now }, sleepUntil: { try await self.sleep(until: $0) })
  }

  func release() { lock.withLock { isHolding = false } }
  func onWait(_ action: @escaping @Sendable () -> Void) { lock.withLock { observer = action } }

  private func sleep(until deadline: Duration) async throws {
    let (holding, action) = lock.withLock {
      waitCount += 1
      if !isHolding { time = max(time, deadline) }
      return (isHolding, observer)
    }
    action?()
    if holding { try await Task.sleep(for: .seconds(3600)) }
  }
}

/// Keeps the chunks of several archives, one session for each declared digest.
actor RecordingReceiver: BlobReceiptTransport {
  private var chunks: [String: [Int: Data]] = [:]
  private var held: (token: String, index: Int)?
  private var beforeSend: (@Sendable (Int) throws -> Void)?
  private(set) var openCount = 0
  private(set) var sent: [String: [Int]] = [:]
  private(set) var isHolding = false

  /// The next send of this chunk waits until its task is cancelled, and then fails like a dropped connection.
  func hold(_ token: String, at index: Int) { held = (token, index) }
  func beforeEachSend(_ action: @escaping @Sendable (Int) throws -> Void) { beforeSend = action }

  func bytes(of token: String) -> Data {
    (chunks[token] ?? [:]).sorted { $0.key < $1.key }.reduce(into: Data()) { $0.append($1.value) }
  }

  func open(_ declaration: BlobUploadDeclaration, idempotencyKey _: String) async throws -> BlobUploadSession {
    openCount += 1
    return BlobUploadSession(token: declaration.digest.hex, chunkSizeBytes: declaration.chunkSizeBytes)
  }

  func status(token: String) async throws -> BlobUploadStatus {
    BlobUploadStatus(receivedIndices: Set((chunks[token] ?? [:]).keys))
  }

  func send(token: String, index: Int, bytes: Data) async throws {
    if let held, held.token == token, held.index == index {
      self.held = nil
      isHolding = true
      defer { isHolding = false }
      do { try await Task.sleep(for: .seconds(3600)) } catch { throw BlobReceiptTransportError.unavailable }
    }
    try beforeSend?(index)
    sent[token, default: []].append(index)
    chunks[token, default: [:]][index] = bytes
  }

  func finalize(token: String) async throws -> BlobStoredReceipt {
    let bytes = bytes(of: token)
    return BlobStoredReceipt(sha256Hex: hexDigest(of: bytes), byteSize: bytes.count, reference: "stored")
  }
}

struct QueuedArchive: Sendable {
  let id: UUID
  let bytes: Data
  let token: String
}

/// A queue over a real journal file, with a rate of one 64 KiB chunk in a second.
struct UploadQueueFixture {
  static let chunk = 65536

  let journal: LocalArchiveJournal
  let journalURL: URL
  let receiver = RecordingReceiver()
  let clock: ManualUploadClock
  let queue: UploadQueue

  init(maxConcurrentUploads: Int = 2, clock: ManualUploadClock = ManualUploadClock()) throws {
    journalURL = FileManager.default.temporaryDirectory.appending(path: "upload-fixture-\(UUID()).journal")
    journal = try LocalArchiveJournal.open(at: journalURL)
    self.clock = clock
    var configuration = AgentConfiguration.defaultValue
    configuration.maxConcurrentUploads = maxConcurrentUploads
    configuration.uploadChunkBytes = Self.chunk
    configuration.maxUploadBytesPerSecond = Self.chunk
    queue = UploadQueue(
      journal: journal, transport: receiver, configuration: configuration,
      retryPolicy: UploadRetryPolicy(initialDelay: 5, maximumDelay: 5), clock: clock.clock
    )
  }

  /// Queues an archive of `chunks` chunks. The seed makes its content, and so its digest, distinct.
  func add(chunks: Int, seed: Int) throws -> QueuedArchive {
    let bytes = Data((0 ..< chunks * Self.chunk).map { UInt8(($0 + seed) % 251) })
    let archive = FileManager.default.temporaryDirectory.appending(path: "upload-fixture-\(UUID()).zip")
    try bytes.write(to: archive)
    let token = hexDigest(of: bytes)
    var entry = try journal.discover(
      fingerprint: ArchiveFingerprint(sha256Hex: token, byteSize: bytes.count),
      routing: fixtureRouting(), managedArchiveURL: archive
    )
    for state in [JournalState.archived, .hashed, .queued] {
      entry = try journal.advance(entryID: entry.id, to: state)
    }
    return QueuedArchive(id: entry.id, bytes: bytes, token: token)
  }

  func entry(_ id: UUID) throws -> JournalEntry {
    try XCTUnwrap(journal.entries.first { $0.id == id })
  }

  @discardableResult
  func run(at seconds: TimeInterval) async -> UploadQueueStatus {
    await queue.runEligible(now: Date(timeIntervalSince1970: seconds))
  }
}

func hexDigest(of bytes: Data) -> String {
  SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

/// Waits for another task to reach a state. After five seconds it fails and returns false, so that the test can end.
@discardableResult
func eventually(
  _ what: String, file: StaticString = #filePath, line: UInt = #line, _ condition: () async throws -> Bool
) async rethrows -> Bool {
  for _ in 0 ..< 500 {
    if try await condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  XCTFail("never happened: \(what)", file: file, line: line)
  return false
}
