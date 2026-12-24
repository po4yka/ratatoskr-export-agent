import AgentCore
import Foundation
import XCTest

/// A long pass stops at once on pause, cancel, sleep, network loss and quit, and goes on from its checkpoint.
final class UploadInterruptionTests: XCTestCase {
  func testPauseStopsARunningUploadWhileItWaitsForTheRate() async throws {
    let fixture = try UploadQueueFixture(clock: ManualUploadClock(holding: true))
    let archive = try fixture.add(chunks: 3, seed: 0)
    let pass = Task { await fixture.run(at: 100) }
    let reached = await eventually("the upload waits for the rate") { fixture.clock.waits == 1 }
    guard reached else { return }

    try await fixture.queue.pause(entryID: archive.id)
    let paused = try fixture.entry(archive.id)
    XCTAssertEqual(paused.state, .queued)
    XCTAssertEqual(paused.uploadCheckpoint?.control, .paused)
    XCTAssertEqual(paused.uploadCheckpoint?.acknowledgedIndices, [0])
    XCTAssertEqual(paused.uploadCheckpoint?.attemptCount, 0)

    fixture.clock.release()
    try await fixture.queue.retryNow(entryID: archive.id, now: Date(timeIntervalSince1970: 200))
    await fixture.run(at: 200)
    let sent = await fixture.receiver.sent[archive.token]
    XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded)
    XCTAssertEqual(sent, [0, 1, 2])
    pass.cancel()
  }

  func testCancelStopsARunningRequest() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 2, seed: 0)
    await fixture.receiver.hold(archive.token, at: 1)
    let pass = Task { await fixture.run(at: 100) }
    let reached = await eventually("the request is on the wire") { await fixture.receiver.isHolding }
    guard reached else { return }

    try await fixture.queue.cancel(entryID: archive.id)
    XCTAssertEqual(try fixture.entry(archive.id).state, .queued)
    XCTAssertEqual(try fixture.entry(archive.id).uploadCheckpoint?.control, .cancelled)
    pass.cancel()
  }

  func testEachInterruptionStopsTheRequestWithoutAnAttemptAndResumesLater() async throws {
    for reason in [UploadInterruption.sleep, .networkLoss, .shutdown] {
      let fixture = try UploadQueueFixture()
      let archive = try fixture.add(chunks: 3, seed: 0)
      await fixture.receiver.hold(archive.token, at: 1)
      let pass = Task { await fixture.run(at: 100) }
      let reached = await eventually("the request is on the wire") { await fixture.receiver.isHolding }
      guard reached else { return }

      await fixture.queue.interrupt(reason)
      let stopped = try fixture.entry(archive.id)
      XCTAssertEqual(stopped.state, .queued, "\(reason)")
      XCTAssertEqual(stopped.uploadCheckpoint?.control, .active, "\(reason)")
      XCTAssertEqual(stopped.uploadCheckpoint?.attemptCount, 0, "\(reason)")

      await fixture.run(at: 200)
      let whileHeld = await fixture.receiver.sent[archive.token]
      XCTAssertEqual(whileHeld, [0], "\(reason)")

      await fixture.queue.resume(reason)
      await fixture.run(at: 300)
      let received = await fixture.receiver.bytes(of: archive.token)
      XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded, "\(reason)")
      XCTAssertTrue(received == archive.bytes, "\(reason)")
      pass.cancel()
    }
  }

  func testUploadsWaitForTheLastInterruptionToEnd() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 1, seed: 0)
    await fixture.queue.interrupt(.sleep)
    await fixture.queue.interrupt(.networkLoss)
    await fixture.queue.resume(.sleep)
    await fixture.run(at: 100)
    XCTAssertEqual(try fixture.entry(archive.id).state, .queued)
    await fixture.queue.resume(.networkLoss)
    await fixture.run(at: 100)
    XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded)
  }

  func testTheRuntimeGoesOnDuringALongUploadAndStopEndsIt() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 2, seed: 0)
    await fixture.receiver.hold(archive.token, at: 1)
    let runtime = OperationalAgentRuntime(components: [UploadRuntimeComponent(queue: fixture.queue)])
    let started = Flag()
    Task {
      await runtime.start()
      started.set()
    }
    let reached = await eventually("the request is on the wire") { await fixture.receiver.isHolding }
    guard reached else { return }
    let returned = await eventually("the reconciliation returns") { started.isSet }
    guard returned else { return }

    await runtime.stop()
    XCTAssertEqual(try fixture.entry(archive.id).state, .queued)
  }

  func testARunningUploadOffersPauseAndCancel() async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 1, seed: 0)
    _ = try fixture.journal.advance(entryID: archive.id, to: .uploading)
    let item = UploadQueueStatus(entries: fixture.journal.entries).items.first
    XCTAssertEqual(item?.canPause, true)
    XCTAssertEqual(item?.canCancel, true)
    XCTAssertEqual(item?.canRetry, false)
  }
}

private final class Flag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  var isSet: Bool { lock.withLock { value } }
  func set() { lock.withLock { value = true } }
}
