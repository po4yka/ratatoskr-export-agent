import Foundation
import XCTest
@testable import AgentCore

/// A journal write that fails during an upload is visible, and the entry goes on without a relaunch.
final class UploadJournalFailureTests: XCTestCase {
  func testAFailedDeferralIsVisibleAndTheEntryRecoversInTheSameProcess() async throws {
    try await assertRecovery { url in
      try setJournalWritable(false, at: url)
      throw BlobReceiptTransportError.unavailable
    }
  }

  func testAFailedCheckpointIsNotAPermanentFailureOfTheUpload() async throws {
    try await assertRecovery { try setJournalWritable(false, at: $0) }
  }

  func testAnIncompleteAppendLeavesNoBytesBehind() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "append-\(UUID()).journal")
    try JournalFile.append(.snapshot([]), to: url)
    let before = try Data(contentsOf: url)
    XCTAssertThrowsError(
      try JournalFile.append(.snapshot([]), to: url) { line, handle in
        try handle.write(contentsOf: line.prefix(10))
        throw CocoaError(.fileWriteOutOfSpace)
      }
    )
    XCTAssertEqual(try Data(contentsOf: url), before)
  }

  private func assertRecovery(
    failing: @escaping @Sendable (URL) throws -> Void, file: StaticString = #filePath, line: UInt = #line
  ) async throws {
    let fixture = try UploadQueueFixture()
    let archive = try fixture.add(chunks: 3, seed: 0)
    let url = fixture.journalURL
    defer { try? setJournalWritable(true, at: url) }
    await fixture.receiver.beforeEachSend { index in
      if index == 1 { try failing(url) }
    }

    let failed = await fixture.run(at: 100)
    XCTAssertEqual(failed.unsavedCount, 1, file: file, line: line)
    XCTAssertEqual(failed.activeCount, 0, file: file, line: line)
    XCTAssertEqual(failed.menuTitle, "Upload state could not be saved", file: file, line: line)

    try setJournalWritable(true, at: url)
    await fixture.receiver.beforeEachSend { _ in }
    let recovered = await fixture.run(at: 200)
    let received = await fixture.receiver.bytes(of: archive.token)
    XCTAssertEqual(recovered.unsavedCount, 0, file: file, line: line)
    XCTAssertEqual(try fixture.entry(archive.id).state, .uploaded, file: file, line: line)
    XCTAssertTrue(received == archive.bytes, file: file, line: line)
    let reopened = try LocalArchiveJournal.open(at: url)
    XCTAssertEqual(reopened.entries.first?.state, .uploaded, file: file, line: line)
  }
}

private func setJournalWritable(_ writable: Bool, at url: URL) throws {
  try FileManager.default.setAttributes(
    [.posixPermissions: writable ? 0o600 : 0o400], ofItemAtPath: url.path
  )
}
