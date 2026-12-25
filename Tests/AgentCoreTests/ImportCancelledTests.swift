import Foundation
import XCTest
@testable import AgentCore

/// The user can stop an import in another client while the agent still uploads.
final class ImportCancelledTests: XCTestCase {
  private static let cancelled = Data(
    #"{"code":"platform.ai_archive.cancelled","message":"The import was cancelled.","retryable":false}"#.utf8
  )

  override func tearDown() {
    PlatformArchiveScenario.reset()
    super.tearDown()
  }

  func testACancelledImportEndsTheUploadOnEveryRoute() async throws {
    let routes: [(name: String, matches: @Sendable (String, String) -> Bool)] = [
      ("open", { $0 == "POST" && $1.hasSuffix("/uploads") }),
      ("status", { method, _ in method == "GET" }),
      ("chunk", { method, _ in method == "PUT" }),
      ("finalize", { $1.hasSuffix("/finalize") && $0 == "POST" }),
    ]
    for route in routes {
      let scenario = try PlatformArchiveScenario.make()
      scenario.server.override { request in
        route.matches(request.httpMethod ?? "", request.url?.path ?? "") ? (409, Self.cancelled) : nil
      }
      let status = await scenario.run(at: 100)
      let entry = try await scenario.entry()
      XCTAssertEqual(entry.state, .queued, route.name)
      XCTAssertNil(entry.uploadCheckpoint?.nextRetryAt, route.name)
      let title = try XCTUnwrap(ImportStatusMenuProjection.titles(entries: [entry]).first)
      XCTAssertTrue(title.hasSuffix(": Import cancelled"), "\(route.name): \(title)")
      XCTAssertEqual(status.menuTitle, "No uploads queued", route.name)
      XCTAssertEqual(status.items.map(\.canSendAgain), [true], route.name)
      XCTAssertFalse(status.items.contains { $0.canPause || $0.canRetry || $0.canCancel }, route.name)

      let requests = scenario.server.log.count
      await scenario.run(at: 100_000)
      XCTAssertEqual(scenario.server.log.count, requests, route.name)
    }
  }

  func testACancelledImportCanBeSentAgain() async throws {
    let scenario = try PlatformArchiveScenario.make()
    scenario.server.override { $0.httpMethod == "PUT" ? (409, Self.cancelled) : nil }
    await scenario.run(at: 100)
    let ended = try await scenario.entry()
    scenario.server.override { _ in nil }

    try await scenario.queue.sendAgain(entryID: ended.id)
    await scenario.run(at: 200)
    let sent = try await scenario.entry()
    XCTAssertEqual(sent.state, .uploaded)
    XCTAssertEqual(sent.idempotencyKey, "\(ended.idempotencyKey)/round-2")
  }

  func testTheQueueGoesOnWithTheNextEntry() async throws {
    let fixture = try UploadQueueFixture(maxConcurrentUploads: 1)
    let stopped = try fixture.add(chunks: 3, seed: 1)
    let next = try fixture.add(chunks: 1, seed: 2)
    await fixture.receiver.beforeEachSend { index in
      if index == 2 { throw BlobReceiptTransportError.importCancelled }
    }
    await fixture.run(at: 100)
    XCTAssertEqual(try fixture.entry(next.id).state, .uploaded)
    XCTAssertEqual(try fixture.entry(stopped.id).state, .queued)
    XCTAssertEqual(try fixture.entry(stopped.id).uploadCheckpoint?.failureReason, .importCancelled)
  }
}
