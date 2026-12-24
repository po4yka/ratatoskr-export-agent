import Foundation
import XCTest
@testable import AgentCore

/// Edge answers that ask the agent to wait: it has no room for the archive now, or it still finalizes the archive.
final class ServerStorageFullTests: XCTestCase {
  private static let storageFull = Data(
    #"{"code":"platform.ai_archive.storage_full","message":"There is no room for this archive now.","retryable":true}"#.utf8
  )
  private static let finalizeRunning = Data(
    #"{"code":"platform.ai_archive.finalize_running","message":"The work goes on.","retryable":true}"#.utf8
  )

  override func tearDown() {
    PlatformArchiveScenario.reset()
    super.tearDown()
  }

  func testAFullServerAtPrepareKeepsTheEntryAndTriesAgain() async throws {
    try await assertWaitsForRoom { $0.httpMethod == "POST" && $0.url?.path == "/v1/ai-archives/chatgpt" }
  }

  func testAFullServerAtOpenKeepsTheEntryAndTriesAgain() async throws {
    try await assertWaitsForRoom { $0.httpMethod == "POST" && $0.url?.path.hasSuffix("/uploads") == true }
  }

  func testRetryAfterOfAFullServerIsHonoured() async throws {
    let scenario = try PlatformArchiveScenario.make()
    ResumableURLProtocol.responseHeaders = ["Retry-After": "600"]
    scenario.server.override { _ in (503, Self.storageFull) }
    await scenario.run(at: 100)
    let next = try await scenario.checkpoint().nextRetryAt
    XCTAssertGreaterThanOrEqual(try XCTUnwrap(next), Date(timeIntervalSince1970: 700))
  }

  func testAnUploadThatRunsOutOfRetriesStillNamesTheFullServer() async throws {
    let scenario = try PlatformArchiveScenario.make(
      retryPolicy: UploadRetryPolicy(initialDelay: 1, maximumDelay: 1, maximumAttempts: 1)
    )
    scenario.server.override { _ in (503, Self.storageFull) }
    for seconds in [100.0, 200] { await scenario.run(at: seconds) }
    let failed = try await scenario.checkpoint()
    XCTAssertEqual(failed.control, .failed)
    let title = try await title(of: scenario)
    XCTAssertTrue(title.hasSuffix(": Upload failed (the server has no room for this archive)"), title)
  }

  func testAnotherFailureEndsTheTextAboutTheFullServer() async throws {
    let scenario = try PlatformArchiveScenario.make()
    scenario.server.override { _ in (503, Self.storageFull) }
    await scenario.run(at: 100)
    scenario.server.override { _ in (503, Data()) }
    await scenario.run(at: 200)
    let title = try await title(of: scenario)
    XCTAssertTrue(title.hasSuffix(": Archived locally"), title)
  }

  func testARunningFinalizeIsAskedAgainWithoutASecondUpload() async throws {
    let scenario = try PlatformArchiveScenario.make()
    scenario.server.override { $0.url?.path.hasSuffix("/finalize") == true ? (503, Self.finalizeRunning) : nil }
    for run in 1 ... 24 { await scenario.run(at: TimeInterval(run * 100)) }
    let waiting = try await scenario.checkpoint()
    XCTAssertEqual(waiting.control, .active)
    XCTAssertEqual(waiting.attemptCount, 24)

    scenario.server.override { _ in nil }
    await scenario.run(at: 10_000)
    let finished = try await scenario.entry()
    XCTAssertEqual(finished.state, .uploaded)
    XCTAssertEqual(scenario.server.opens.count, 1)
    XCTAssertEqual(scenario.server.log.filter { $0.hasPrefix("PUT ") }.count, 3)
  }

  func testTheDefaultRetriesOutlastALongFinalize() {
    let policy = UploadRetryPolicy()
    let start = Date(timeIntervalSince1970: 0)
    let end = (1 ... policy.maximumAttempts).reduce(start) { policy.nextEligible(at: $0, attempt: $1) }
    XCTAssertGreaterThan(end.timeIntervalSince(start), 12 * 3600)
  }

  private func assertWaitsForRoom(
    line: UInt = #line, refusing matches: @escaping @Sendable (URLRequest) -> Bool
  ) async throws {
    let scenario = try PlatformArchiveScenario.make()
    scenario.server.override { matches($0) ? (503, Self.storageFull) : nil }
    await scenario.run(at: 100)
    let waiting = try await scenario.checkpoint()
    XCTAssertEqual(waiting.control, .active, line: line)
    XCTAssertEqual(waiting.attemptCount, 1, line: line)
    let waitingTitle = try await title(of: scenario)
    XCTAssertTrue(waitingTitle.hasSuffix(": Waiting: the server has no room for this archive"), waitingTitle, line: line)

    let requests = scenario.server.log.count
    await scenario.run(at: 100)
    XCTAssertEqual(scenario.server.log.count, requests, "no request before the retry time", line: line)

    scenario.server.override { _ in nil }
    await scenario.run(at: 200)
    let finished = try await scenario.entry()
    XCTAssertEqual(finished.state, .uploaded, line: line)
    let finishedTitle = try await title(of: scenario)
    XCTAssertFalse(finishedTitle.contains("no room"), finishedTitle, line: line)
  }

  private func title(of scenario: PlatformArchiveScenario) async throws -> String {
    let entry = try await scenario.entry()
    return try XCTUnwrap(ImportStatusMenuProjection.titles(entries: [entry]).first)
  }
}
