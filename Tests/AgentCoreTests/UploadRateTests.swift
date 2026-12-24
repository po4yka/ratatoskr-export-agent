import AgentCore
import Foundation
import XCTest

/// `maxUploadBytesPerSecond` is a rate over real time, and one pass sends an archive to its end.
final class UploadRateTests: XCTestCase {
  func testOnePassSendsTheWholeArchiveAtTheConfiguredRate() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 5, seed: 0)

    await fixture.run(at: 100)

    let received = await fixture.receiver.bytes(of: archive.token)
    XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded)
    XCTAssertTrue(received == archive.bytes)
    // The first chunk goes at once, and each later one waits for a second.
    XCTAssertEqual(fixture.clock.now, .seconds(4))
  }

  func testParallelUploadsShareTheRate() async throws {
    let fixture = try UploadQueueFixture()
    let first = try fixture.add(chunks: 3, seed: 0)
    let second = try fixture.add(chunks: 3, seed: 1)

    await fixture.run(at: 100)

    XCTAssertEqual(try fixture.entry(first.id).state, .uploaded)
    XCTAssertEqual(try fixture.entry(second.id).state, .uploaded)
    XCTAssertEqual(fixture.clock.now, .seconds(5))
  }

  func testTheCheckpointIsStoredBeforeTheNextChunkWaits() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 4, seed: 0)
    let seen = AcknowledgedCounts()
    fixture.clock.onWait { [journal = fixture.journal] in
      seen.append(journal.entries.first?.uploadCheckpoint?.acknowledgedIndices.count ?? 0)
    }

    await fixture.run(at: 100)

    XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded)
    XCTAssertEqual(seen.values, [1, 2, 3])
  }

  func testAWaitingArchiveTakesTheSlotInTheSamePass() async throws {
    let fixture = try UploadQueueFixture(maxConcurrentUploads: 1)
    let first = try fixture.add(chunks: 2, seed: 0)
    let second = try fixture.add(chunks: 2, seed: 1)

    await fixture.run(at: 100)

    XCTAssertEqual(try fixture.entry(first.id).state, .uploaded)
    XCTAssertEqual(try fixture.entry(second.id).state, .uploaded)
  }

  func testAFailureLateInAPassDelaysTheRetryFromThatMoment() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 4, seed: 0)
    await fixture.receiver.beforeEachSend { index in
      if index == 3 { throw BlobReceiptTransportError.unavailable }
    }

    await fixture.run(at: 100)

    // Three seconds of waits, then the first retry delay of five seconds.
    XCTAssertEqual(
      try fixture.entry(archive.id).uploadCheckpoint?.nextRetryAt, Date(timeIntervalSince1970: 108)
    )
  }

  func testASecondTriggerStartsAFreeSlotButNeverTheSameEntryTwice() async throws {
    let fixture = try UploadQueueFixture()
    let large = try fixture.add(chunks: 3, seed: 0)
    await fixture.receiver.hold(large.token, at: 1)
    let pass = Task { await fixture.run(at: 100) }
    let reached = await eventually("the large archive is on the wire") { await fixture.receiver.isHolding }
    guard reached else { return }

    let small = try fixture.add(chunks: 1, seed: 1)
    await fixture.run(at: 130)
    let opens = await fixture.receiver.openCount
    XCTAssertEqual(try fixture.entry(small.id).state, .uploaded)
    XCTAssertEqual(try fixture.entry(large.id).state, .uploading)
    XCTAssertEqual(opens, 2)

    await fixture.queue.interrupt(.shutdown)
    XCTAssertEqual(try fixture.entry(large.id).state, .queued)
    pass.cancel()
  }
}

private final class AcknowledgedCounts: @unchecked Sendable {
  private let lock = NSLock()
  private var counts: [Int] = []
  var values: [Int] { lock.withLock { counts } }
  func append(_ count: Int) { lock.withLock { counts.append(count) } }
}
