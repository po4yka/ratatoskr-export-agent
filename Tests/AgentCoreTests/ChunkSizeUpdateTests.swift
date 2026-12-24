import Foundation
import XCTest
@testable import AgentCore

/// An update of the agent raises the chunk size while an upload is under way.
final class ChunkSizeUpdateTests: XCTestCase {
  private static let oldChunk = 65536
  private static let newChunk = 4 * 65536

  func testAnUploadResumedAfterTheUpdateKeepsItsStoredPlan() async throws {
    let platform = PlanKeepingPlatform(failingChunk: 2)
    let (journal, bytes) = try queuedArchive()
    await run(journal, platform, chunk: Self.oldChunk, at: 100)
    XCTAssertEqual(journal.entries.first?.uploadCheckpoint?.acknowledgedIndices, [0, 1])

    await run(journal, platform, chunk: Self.newChunk, at: 200)
    XCTAssertEqual(journal.entries.first?.state, .uploaded)
    let (declared, sent, stored) = await (platform.declared, platform.sent, platform.bytes)
    XCTAssertEqual(declared, [Self.oldChunk])
    XCTAssertEqual(sent, [0, 1, 2, 3, 4])
    XCTAssertEqual(stored, bytes)
  }

  /// Edge has the session but the agent never got its token. Edge refuses another declaration for that session.
  func testAnOpenWhoseAnswerWasLostIsRepeatedWithItsOwnPlan() async throws {
    let platform = PlanKeepingPlatform(losingOpenAnswer: true)
    let (journal, bytes) = try queuedArchive()
    await run(journal, platform, chunk: Self.oldChunk, at: 100)
    XCTAssertNil(journal.entries.first?.uploadCheckpoint?.resumptionToken)

    await run(journal, platform, chunk: Self.newChunk, at: 200)
    XCTAssertEqual(journal.entries.first?.state, .uploaded)
    let (declared, stored) = await (platform.declared, platform.bytes)
    XCTAssertEqual(declared, [Self.oldChunk, Self.oldChunk])
    XCTAssertEqual(stored, bytes)
  }

  private func run(
    _ journal: LocalArchiveJournal, _ platform: PlanKeepingPlatform, chunk: Int, at seconds: TimeInterval
  ) async {
    var configuration = AgentConfiguration.defaultValue
    configuration.uploadChunkBytes = chunk
    let queue = UploadQueue(
      journal: journal, operationTransport: platform, configuration: configuration,
      retryPolicy: UploadRetryPolicy(initialDelay: 1, maximumDelay: 1)
    )
    await queue.runEligible(now: Date(timeIntervalSince1970: seconds))
  }

  private func queuedArchive() throws -> (LocalArchiveJournal, Data) {
    let bytes = Data((0 ..< 4 * Self.oldChunk + 100).map { UInt8($0 % 251) })
    let base = FileManager.default.temporaryDirectory.appending(path: "chunk-size-\(UUID())")
    let archive = base.appendingPathExtension("zip")
    try bytes.write(to: archive)
    let journal = try LocalArchiveJournal.open(at: base.appendingPathExtension("journal"))
    let entry = try journal.discover(
      fingerprint: ArchiveFingerprint(sha256Hex: hexDigest(of: bytes), byteSize: bytes.count),
      routing: fixtureRouting(), managedArchiveURL: archive
    )
    for state in [JournalState.archived, .hashed, .queued] {
      _ = try journal.advance(entryID: entry.id, to: state)
    }
    return (journal, bytes)
  }
}

/// Keeps one session and, like Edge, refuses an open with another chunk size and a chunk outside the plan.
private actor PlanKeepingPlatform: PlatformArchiveOperationTransport {
  private var failingChunk: Int?
  private var losingOpenAnswer: Bool
  private var chunks: [Int: Data] = [:]
  private(set) var declared: [Int] = []
  private(set) var sent: [Int] = []

  init(failingChunk: Int? = nil, losingOpenAnswer: Bool = false) {
    self.failingChunk = failingChunk
    self.losingOpenAnswer = losingOpenAnswer
  }

  var bytes: Data { chunks.sorted { $0.key < $1.key }.reduce(into: Data()) { $0.append($1.value) } }

  func prepare(
    provider _: PlatformArchiveProvider, fingerprint _: ArchiveFingerprint, idempotencyKey _: String
  ) async throws -> PlatformArchivePrepared {
    PlatformArchivePrepared(operationID: UUID(uuidString: "00000000-0000-0000-0000-000000000331")!)
  }

  func openTransfer(
    provider _: PlatformArchiveProvider, operationID _: UUID,
    declaration: BlobUploadDeclaration, idempotencyKey _: String
  ) async throws -> BlobUploadSession {
    declared.append(declaration.chunkSizeBytes)
    guard declaration.chunkSizeBytes == declared[0] else { throw PlatformDeviceTransportError.refusedPermanently }
    if losingOpenAnswer {
      losingOpenAnswer = false
      throw PlatformDeviceTransportError.unavailable
    }
    return BlobUploadSession(token: "plan", chunkSizeBytes: declaration.chunkSizeBytes)
  }

  func transferStatus(
    provider _: PlatformArchiveProvider, operationID _: UUID, token _: String
  ) async throws -> BlobUploadStatus { BlobUploadStatus(receivedIndices: Set(chunks.keys)) }

  func sendChunk(
    provider _: PlatformArchiveProvider, operationID _: UUID, token _: String, index: Int, bytes: Data
  ) async throws {
    if failingChunk == index {
      failingChunk = nil
      throw PlatformDeviceTransportError.unavailable
    }
    guard bytes.count <= declared[0] else { throw PlatformDeviceTransportError.refusedPermanently }
    sent.append(index)
    chunks[index] = bytes
  }

  func finalizeTransfer(
    provider _: PlatformArchiveProvider, operationID _: UUID, token _: String
  ) async throws -> BlobStoredReceipt {
    BlobStoredReceipt(sha256Hex: hexDigest(of: bytes), byteSize: bytes.count, reference: "stored")
  }
}
