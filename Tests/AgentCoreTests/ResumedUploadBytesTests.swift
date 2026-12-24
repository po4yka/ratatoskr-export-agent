import AgentCore
import CryptoKit
import Foundation
import XCTest

/// Compares the bytes that the receiver holds with the file, after an upload that did not start from nothing.
final class ResumedUploadBytesTests: XCTestCase {
  private static let chunkSize = 65536

  func testAcknowledgedChunksAtTheStart() async throws {
    try await assertResumeDeliversTheFile(acknowledged: [0, 1], sends: [2, 3])
  }

  func testAcknowledgedChunksAroundAGap() async throws {
    try await assertResumeDeliversTheFile(acknowledged: [0, 2], sends: [1, 3])
  }

  func testEverythingAcknowledgedExceptTheLastShortChunk() async throws {
    try await assertResumeDeliversTheFile(acknowledged: [0, 1, 2], sends: [3])
  }

  func testALostConnectionInterruptsAnUploadAndTheSecondPassDeliversTheFile() async throws {
    let bytes = patternedBytes(count: 4 * Self.chunkSize + 123)
    let receiver = AssemblingReceiver(failingOnceAt: 2)
    let (queue, _) = try makeQueue(bytes: bytes, receiver: receiver, configuration: smallChunks())

    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 100))
    let interrupted = await queue.entries().first
    XCTAssertEqual(interrupted?.state, .queued)
    XCTAssertEqual(interrupted?.uploadCheckpoint?.acknowledgedIndices, [0, 1])

    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 200))
    let assembled = await receiver.assembled
    let declarations = await receiver.declarations
    let finished = await queue.entries().first
    XCTAssertTrue(assembled == bytes, "the receiver holds other bytes than the file")
    XCTAssertEqual(declarations.map(\.digest.hex), [sha256Hex(bytes)])
    XCTAssertEqual(finished?.state, .uploaded)
  }

  func testAFileThatShrankBetweenTwoPassesStopsBeforeAnotherChunkIsSent() async throws {
    let bytes = patternedBytes(count: 150_000)
    let receiver = AssemblingReceiver(failingOnceAt: 1)
    let (queue, archive) = try makeQueue(bytes: bytes, receiver: receiver, configuration: smallChunks())

    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 100))
    try bytes.prefix(70000).write(to: archive)
    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 200))

    let sent = await receiver.sentIndices
    let finalizations = await receiver.finalizations
    let entry = await queue.entries().first
    XCTAssertEqual(sent, [0])
    XCTAssertEqual(finalizations, 0)
    XCTAssertEqual(entry?.state, .queued)
    XCTAssertEqual(entry?.uploadCheckpoint?.control, .failed)
  }

  func testAFileThatChangedBetweenTwoPassesIsNeverReportedAsUploaded() async throws {
    let bytes = patternedBytes(count: 150_000)
    let receiver = AssemblingReceiver(failingOnceAt: 1)
    let (queue, archive) = try makeQueue(bytes: bytes, receiver: receiver, configuration: smallChunks())

    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 100))
    try Data(repeating: 9, count: bytes.count).write(to: archive)
    _ = await queue.runEligible(now: Date(timeIntervalSince1970: 200))

    let declarations = await receiver.declarations
    let finalizations = await receiver.finalizations
    let entry = await queue.entries().first
    XCTAssertEqual(declarations.map(\.digest.hex), [sha256Hex(bytes)])
    XCTAssertEqual(finalizations, 1)
    XCTAssertEqual(entry?.state, .queued)
    XCTAssertEqual(entry?.uploadCheckpoint?.control, .failed)
  }

  private func assertResumeDeliversTheFile(
    acknowledged: Set<Int>, sends expected: [Int], file: StaticString = #filePath, line: UInt = #line
  ) async throws {
    let bytes = patternedBytes(count: 3 * Self.chunkSize + 100)
    let archive = try temporaryArchive(holding: bytes)
    let receiver = AssemblingReceiver(holding: acknowledged, of: bytes, chunkSize: Self.chunkSize)
    var failure: (any Error)?
    do {
      _ = try await ResumableArchiveUploader(chunkSize: Self.chunkSize).upload(
        archiveURL: archive,
        fingerprint: ArchiveFingerprint(sha256Hex: sha256Hex(bytes), byteSize: bytes.count),
        mediaType: "application/zip",
        idempotencyKey: "key",
        checkpoint: BlobUploadSession(token: AssemblingReceiver.token, chunkSizeBytes: Self.chunkSize),
        transport: receiver
      )
    } catch { failure = error }
    let sent = await receiver.sentIndices
    let assembled = await receiver.assembled
    XCTAssertEqual(sent, expected, file: file, line: line)
    XCTAssertTrue(assembled == bytes, "the receiver holds other bytes than the file", file: file, line: line)
    XCTAssertNil(failure, file: file, line: line)
  }
}

private func smallChunks() -> AgentConfiguration {
  var configuration = AgentConfiguration.defaultValue
  configuration.uploadChunkBytes = 65536
  return configuration
}

private func makeQueue(
  bytes: Data, receiver: AssemblingReceiver, configuration: AgentConfiguration
) throws -> (UploadQueue, URL) {
  let archive = try temporaryArchive(holding: bytes)
  let journal = try LocalArchiveJournal.open(
    at: FileManager.default.temporaryDirectory.appending(path: "resumed-\(UUID().uuidString).journal")
  )
  let fingerprint = ArchiveFingerprint(sha256Hex: sha256Hex(bytes), byteSize: bytes.count)
  var entry = try journal.discover(fingerprint: fingerprint, routing: fixtureRouting(), managedArchiveURL: archive)
  for state in [JournalState.archived, .hashed, .queued] {
    entry = try journal.advance(entryID: entry.id, to: state)
  }
  return (UploadQueue(journal: journal, transport: receiver, configuration: configuration), archive)
}

/// Neighbouring chunks differ, because 251 does not divide a chunk size.
private func patternedBytes(count: Int) -> Data {
  Data((0 ..< count).map { UInt8($0 % 251) })
}

private func temporaryArchive(holding bytes: Data) throws -> URL {
  let url = FileManager.default.temporaryDirectory.appending(path: "resumed-\(UUID().uuidString).zip")
  try bytes.write(to: url)
  return url
}

private func sha256Hex(_ bytes: Data) -> String {
  SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

/// Keeps the body of each chunk, and answers `finalize` with the digest and size of what it really holds.
private actor AssemblingReceiver: BlobReceiptTransport {
  static let token = "rst_assembling"

  private var chunks: [Int: Data] = [:]
  private(set) var sentIndices: [Int] = []
  private(set) var declarations: [BlobUploadDeclaration] = []
  private(set) var finalizations = 0

  private var failingIndex: Int?

  init(failingOnceAt index: Int) { failingIndex = index }

  init(holding indices: Set<Int>, of bytes: Data, chunkSize: Int) {
    for index in indices {
      chunks[index] = bytes.dropFirst(index * chunkSize).prefix(chunkSize)
    }
  }

  var assembled: Data {
    chunks.sorted { $0.key < $1.key }.reduce(into: Data()) { $0.append($1.value) }
  }

  func open(_ declaration: BlobUploadDeclaration, idempotencyKey _: String) async throws -> BlobUploadSession {
    declarations.append(declaration)
    return BlobUploadSession(token: Self.token, chunkSizeBytes: declaration.chunkSizeBytes)
  }

  func status(token _: String) async throws -> BlobUploadStatus {
    BlobUploadStatus(receivedIndices: Set(chunks.keys))
  }

  func send(token _: String, index: Int, bytes: Data) async throws {
    if index == failingIndex {
      failingIndex = nil
      throw BlobReceiptTransportError.unavailable
    }
    sentIndices.append(index)
    chunks[index] = bytes
  }

  func finalize(token _: String) async throws -> BlobStoredReceipt {
    finalizations += 1
    return BlobStoredReceipt(sha256Hex: sha256Hex(assembled), byteSize: assembled.count, reference: "stored")
  }
}
