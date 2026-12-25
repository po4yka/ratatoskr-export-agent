import Foundation
import XCTest
@testable import AgentCore

/// When Platform says that the operation ended as failed or cancelled, only Send Again goes on.
final class EndedOperationTests: XCTestCase {
  private static let operationRequest = "GET /v1/operations/\(FakePlatformServer.operationID)"

  override func tearDown() {
    PlatformArchiveScenario.reset()
    super.tearDown()
  }

  func testARefusedUploadOfAnEndedOperationOffersSendAgain() async throws {
    for (operation, row) in [("failed", "Import failed"), ("cancelled", "Import cancelled")] {
      let scenario = try refusedScenario(operation: (200, #"{"status":"\#(operation)"}"#))
      let status = await scenario.run(at: 100)
      let entry = try await scenario.entry()
      XCTAssertEqual(status.items.map(\.canSendAgain), [true], operation)
      XCTAssertEqual(status.items.map(\.canRetry), [false], operation)
      let title = try XCTUnwrap(ImportStatusMenuProjection.titles(entries: [entry]).first)
      XCTAssertTrue(title.contains(": \(row) — last known"), title)
      let journal = await scenario.queue.journal
      XCTAssertEqual(try LocalArchiveJournal.open(at: journal.url).entries, [entry])

      let requests = scenario.server.log.count
      await scenario.run(at: 100_000)
      XCTAssertEqual(scenario.server.log.count, requests, "nothing goes on by itself")
      XCTAssertEqual(scenario.server.log.filter { $0 == Self.operationRequest }.count, 1)

      scenario.server.override { _ in nil }
      try await scenario.queue.sendAgain(entryID: entry.id)
      await scenario.run(at: 200_000)
      let sent = try await scenario.entry()
      XCTAssertEqual(sent.state, .uploaded, operation)
      XCTAssertEqual(sent.idempotencyKey, "\(entry.idempotencyKey)/round-2")
    }
  }

  func testOnlyAFailureNeedsAttention() async throws {
    let failed = try await refusedScenario(operation: (200, #"{"status":"failed"}"#)).run(at: 100)
    XCTAssertEqual(failed.menuTitle, "1 upload need attention")
    let cancelled = try await refusedScenario(operation: (200, #"{"status":"cancelled"}"#)).run(at: 100)
    XCTAssertEqual(cancelled.menuTitle, "No uploads queued")
  }

  func testAnyOtherAnswerKeepsRetryNow() async throws {
    let answers = [
      (200, #"{"status":"accepted"}"#), (200, #"{"status":"running"}"#), (200, #"{"status":"succeeded"}"#),
      (200, "not json"), (404, ""), (503, ""),
    ]
    for answer in answers {
      let scenario = try refusedScenario(operation: answer)
      let status = await scenario.run(at: 100)
      let entry = try await scenario.entry()
      XCTAssertEqual(status.items.map(\.canRetry), [true], "\(answer)")
      XCTAssertEqual(status.items.map(\.canSendAgain), [false], "\(answer)")
      XCTAssertNil(entry.backendImport, "\(answer)")
      let title = try XCTUnwrap(ImportStatusMenuProjection.titles(entries: [entry]).first)
      XCTAssertTrue(title.hasSuffix(": Upload failed"), title)
      XCTAssertEqual(scenario.server.log.filter { $0 == Self.operationRequest }.count, 1, "\(answer)")
    }
  }

  func testAnUploadWithoutAnOperationAsksNothing() async throws {
    let scenario = try PlatformArchiveScenario.make(asksOperations: true)
    scenario.server.override { _ in (422, Data()) }
    let status = await scenario.run(at: 100)
    XCTAssertEqual(status.items.map(\.canRetry), [true])
    XCTAssertEqual(scenario.server.log, ["POST /v1/ai-archives/chatgpt"])
  }

  func testAPolledCancelSaysThatTheImportWasCancelled() async throws {
    let entry = try await polled(stored: nil)
    XCTAssertEqual(entry.backendImport?.presentation, .cancelled)
    let title = try XCTUnwrap(ImportStatusMenuProjection.titles(entries: [entry]).first)
    XCTAssertTrue(title.contains(": Import cancelled — last known"), title)
    XCTAssertTrue(entry.canSendAgain)
  }

  func testAFailureFromAnOlderVersionKeepsItsText() async throws {
    let entry = try await polled(stored: .failed)
    XCTAssertEqual(entry.backendImport?.presentation, .failed)
    XCTAssertTrue(entry.canSendAgain)
  }

  /// An uploaded entry after one poll that answers `cancelled`.
  private func polled(stored: BackendImportPresentation?) async throws -> JournalEntry {
    let scenario = try PlatformArchiveScenario.make()
    await scenario.run(at: 100)
    let journal = await scenario.queue.journal
    let entry = try await scenario.entry()
    let operationID = try XCTUnwrap(entry.operationID)
    if let stored {
      _ = try journal.recordBackendObservation(
        entryID: entry.id, operationID: operationID, presentation: stored, observedAt: Date(timeIntervalSince1970: 150)
      )
    }
    let poller = BackendImportPollCoordinator(journal: journal, polling: CancelledOperation())
    let updated = await poller.refresh(entryID: entry.id, observedAt: Date(timeIntervalSince1970: 200))
    return try XCTUnwrap(updated)
  }

  /// Finalize is refused for good, and the operation route gives this answer.
  private func refusedScenario(operation: (Int, String)) throws -> PlatformArchiveScenario {
    let scenario = try PlatformArchiveScenario.make(asksOperations: true)
    scenario.server.override { request in
      let path = request.url?.path ?? ""
      if path.hasPrefix("/v1/operations/") { return (operation.0, Data(operation.1.utf8)) }
      return path.hasSuffix("/finalize") ? (422, Data()) : nil
    }
    return scenario
  }
}

private struct CancelledOperation: BackendOperationPolling {
  func fetchOperation(_: UUID) async throws -> Data { Data(#"{"status":"cancelled"}"#.utf8) }
}
