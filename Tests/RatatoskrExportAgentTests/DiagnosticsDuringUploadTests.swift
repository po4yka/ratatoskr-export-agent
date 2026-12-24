import AgentCore
import Foundation
import XCTest

@testable import RatatoskrExportAgent

/// Diagnostics reads the journal and never writes it, also while an upload runs.
@MainActor
final class DiagnosticsDuringUploadTests: XCTestCase {
  func testARunningUploadThenDiagnosticsThenARelaunch() throws {
    let upload = try RunningUpload()
    let (url, journal) = (upload.url, upload.journal)
    let before = try Data(contentsOf: url)

    // The first call is a window without a runtime, which reads the file; the second one has the open journal.
    for openJournal in [nil, journal] {
      _ = DiagnosticsSnapshotLoader.loadContext(
        notificationAuthorization: .deniedOrUnavailable,
        journal: openJournal,
        applicationSupportDirectory: upload.support
      )
    }
    XCTAssertEqual(try Data(contentsOf: url), before)

    _ = try journal.checkpoint(
      entryID: upload.entryID,
      upload: UploadCheckpoint(resumptionToken: "rst", chunkSizeBytes: 1, acknowledgedIndices: [0])
    )
    _ = try journal.advance(entryID: upload.entryID, to: .uploaded)
    let relaunched = try LocalArchiveJournal.open(at: url)
    XCTAssertEqual(relaunched.entries.map(\.state), [.uploaded])
  }

  func testDiagnosticsShowsTheRunningUploadOfTheOpenJournal() throws {
    let upload = try RunningUpload()
    let context = DiagnosticsSnapshotLoader.loadContext(
      notificationAuthorization: .deniedOrUnavailable,
      journal: upload.journal,
      applicationSupportDirectory: upload.support
    )
    XCTAssertEqual(context.entries, upload.journal.entries)
    XCTAssertEqual(
      context.snapshot.queue,
      .available(.init(active: 1, queued: 0, paused: 0, retrying: 0, failed: 0))
    )
  }

  func testWithoutARuntimeAnInterruptedUploadIsQueuedAndTheFileStaysAsItIs() throws {
    let upload = try RunningUpload()
    let url = upload.url
    let before = try Data(contentsOf: url)
    let context = DiagnosticsSnapshotLoader.loadContext(
      notificationAuthorization: .deniedOrUnavailable, applicationSupportDirectory: upload.support
    )
    XCTAssertEqual(
      context.snapshot.queue,
      .available(.init(active: 0, queued: 1, paused: 0, retrying: 0, failed: 0))
    )
    XCTAssertEqual(try Data(contentsOf: url), before)
  }

  func testADamagedJournalRequiresAttentionAndStaysAsItIs() throws {
    let upload = try RunningUpload()
    let url = upload.url
    let damaged = try Data(contentsOf: url) + Data("no journal record\n".utf8)
    try damaged.write(to: url)
    let context = DiagnosticsSnapshotLoader.loadContext(
      notificationAuthorization: .deniedOrUnavailable, applicationSupportDirectory: upload.support
    )
    XCTAssertEqual(context.snapshot.journal, .requiresAttention)
    XCTAssertEqual(try Data(contentsOf: url), damaged)
  }
}

/// A journal whose one entry is in the middle of its upload.
private struct RunningUpload {
  let support: URL
  let url: URL
  let journal: LocalArchiveJournal
  let entryID: UUID

  init() throws {
    support = FileManager.default.temporaryDirectory.appending(path: "diagnostics-upload-\(UUID())")
    url = support.appending(path: "ExportAgent/archive-journal.jsonl")
    journal = try LocalArchiveJournal.open(at: url)
    entryID = try journal.discover(
      fingerprint: ArchiveFingerprint(sha256Hex: String(repeating: "b", count: 64), byteSize: 2),
      routing: appFixtureRouting(),
      managedArchiveURL: support.appending(path: "managed.zip")
    ).id
    for state in [JournalState.archived, .hashed, .queued, .uploading] {
      _ = try journal.advance(entryID: entryID, to: state)
    }
  }
}
