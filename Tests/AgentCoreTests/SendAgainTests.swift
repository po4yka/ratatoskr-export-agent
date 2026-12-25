import Foundation
import XCTest
@testable import AgentCore

/// Only the user starts a new round, and only for an import that ended without a result.
final class SendAgainTests: XCTestCase {
  override func tearDown() {
    PlatformArchiveScenario.reset()
    super.tearDown()
  }

  func testAFailedImportIsSentAgainInANewRound() async throws {
    let (scenario, journal, keys) = try await endedScenario(.failed)
    let ended = try await scenario.entry()
    let status = await scenario.run(at: 200)
    XCTAssertEqual(keys.values.count, 1, "nothing is sent again by itself")
    XCTAssertEqual(status.items.map(\.canSendAgain), [true])
    XCTAssertEqual(status.items.map(\.canRetry), [false])

    try await scenario.queue.sendAgain(entryID: ended.id)
    let fresh = try await scenario.entry()
    XCTAssertEqual(fresh.id, ended.id)
    XCTAssertEqual(fresh.state, .queued)
    XCTAssertEqual(fresh.idempotencyKey, "\(ended.idempotencyKey)/round-2")
    XCTAssertNil(fresh.operationID)
    XCTAssertNil(fresh.uploadCheckpoint)
    XCTAssertNil(fresh.backendImport)
    XCTAssertEqual(try LocalArchiveJournal.open(at: journal.url).entries, [fresh])

    await scenario.run(at: 300)
    let sent = try await scenario.entry()
    XCTAssertEqual(sent.state, .uploaded)
    XCTAssertEqual(keys.values, [ended.idempotencyKey, fresh.idempotencyKey])
    XCTAssertEqual(scenario.server.opens.map(\.key), [ended.idempotencyKey, fresh.idempotencyKey])
  }

  func testARepeatInsideARoundKeepsItsKey() async throws {
    let (scenario, _, keys) = try await endedScenario(.failed)
    let first = try await scenario.entry()
    try await scenario.queue.sendAgain(entryID: first.id)
    keys.failNext()
    await scenario.run(at: 200)
    await scenario.run(at: 300)
    let round = "\(first.idempotencyKey)/round-2"
    XCTAssertEqual(keys.values, [first.idempotencyKey, round, round])
  }

  func testTheThirdRoundSurvivesACompaction() async throws {
    let (scenario, journal, _) = try await endedScenario(.failed)
    let first = try await scenario.entry()
    try await scenario.queue.sendAgain(entryID: first.id)
    await scenario.run(at: 200)
    try end(first.id, in: journal, as: .failed)
    try await scenario.queue.sendAgain(entryID: first.id)
    let third = try await scenario.entry()
    XCTAssertEqual(third.idempotencyKey, "\(first.idempotencyKey)/round-3")

    try JournalFile.compact([third.id: third], at: journal.url, maximumBytes: 8192)
    XCTAssertEqual(try Data(contentsOf: journal.url).filter { $0 == 10 }.count, 1)
    XCTAssertEqual(try LocalArchiveJournal.open(at: journal.url).entries, [third])
  }

  func testAResultOrARunningImportOffersNoNewRound() async throws {
    let presentations: [BackendImportPresentation] = [
      .importedComplete, .importedWithGaps(gapCount: 2), .unverified, .processing,
    ]
    for presentation in presentations {
      let (scenario, _, _) = try await endedScenario(presentation)
      let before = try await scenario.entry()
      let status = await scenario.queue.status()
      XCTAssertFalse(status.items.contains(where: \.canSendAgain), "\(presentation)")
      await assertSendAgain(scenario, throws: .notEnded)
      let after = try await scenario.entry()
      XCTAssertEqual(after, before)
    }
  }

  func testAnArchiveWithoutItsManagedCopyIsRefused() async throws {
    let (scenario, _, _) = try await endedScenario(.failed)
    let before = try await scenario.entry()
    try FileManager.default.removeItem(atPath: try XCTUnwrap(before.managedArchivePath))
    await assertSendAgain(scenario, throws: .archiveMissing)
    let after = try await scenario.entry()
    XCTAssertEqual(after, before)
  }

  func testAnEntryOfAnOlderJournalIsInTheFirstRound() async throws {
    let scenario = try PlatformArchiveScenario.make()
    let entry = try await scenario.entry()
    var fields = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
    fields["round"] = nil
    let decoded = try JSONDecoder().decode(JournalEntry.self, from: JSONSerialization.data(withJSONObject: fields))
    XCTAssertEqual(decoded, entry)
    XCTAssertTrue(JournalIdentity.matches(decoded))
  }

  private func endedScenario(
    _ presentation: BackendImportPresentation
  ) async throws -> (PlatformArchiveScenario, LocalArchiveJournal, PrepareKeys) {
    let scenario = try PlatformArchiveScenario.make()
    let keys = PrepareKeys()
    scenario.server.override { keys.answer($0) }
    await scenario.run(at: 100)
    let journal = await scenario.queue.journal
    try end(try await scenario.entry().id, in: journal, as: presentation)
    return (scenario, journal, keys)
  }

  private func end(_ id: UUID, in journal: LocalArchiveJournal, as presentation: BackendImportPresentation) throws {
    let operationID = try XCTUnwrap(journal.entries.first?.operationID)
    _ = try journal.recordBackendObservation(
      entryID: id, operationID: operationID, presentation: presentation, observedAt: Date(timeIntervalSince1970: 150)
    )
    if presentation.isTerminal { _ = try journal.advance(entryID: id, to: .confirmed) }
  }

  private func assertSendAgain(
    _ scenario: PlatformArchiveScenario, throws expected: SendAgainError, line: UInt = #line
  ) async {
    do {
      try await scenario.queue.sendAgain(entryID: try await scenario.entry().id)
      XCTFail("a new round began", line: line)
    } catch {
      XCTAssertEqual(error as? SendAgainError, expected, line: line)
    }
  }
}

/// Records the key of each prepare request and can refuse the next one.
private final class PrepareKeys: @unchecked Sendable {
  private let lock = NSLock()
  private var keys: [String] = []
  private var failing = false

  var values: [String] { lock.withLock { keys } }

  func failNext() { lock.withLock { failing = true } }

  func answer(_ request: URLRequest) -> (Int, Data)? {
    guard request.httpMethod == "POST", request.url?.path == "/v1/ai-archives/chatgpt" else { return nil }
    return lock.withLock {
      keys.append(request.value(forHTTPHeaderField: "Idempotency-Key") ?? "")
      defer { failing = false }
      return failing ? (503, Data()) : nil
    }
  }
}
