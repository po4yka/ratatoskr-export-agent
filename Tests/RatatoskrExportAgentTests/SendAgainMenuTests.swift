import AgentCore
import AppKit
@testable import RatatoskrExportAgent
import XCTest

@MainActor
final class SendAgainMenuTests: XCTestCase {
  func testAFailedImportOffersSendAgainOnly() {
    let entry = makeEntry(state: .confirmed, import: .failed)
    let actions = uploadActions(for: entry)
    XCTAssertEqual(actions.map(\.title), ["Send Again"])
    XCTAssertEqual(actions.map { $0.representedObject as? UUID }, [entry.id])
    XCTAssertTrue(actions.allSatisfy { $0.target is AgentMenuCoordinator && $0.action != nil })
  }

  func testACancelledImportOffersSendAgainOnly() {
    let checkpoint = UploadCheckpoint(chunkSizeBytes: 1, control: .failed, failureReason: .importCancelled)
    XCTAssertEqual(uploadActions(for: makeEntry(state: .queued, checkpoint: checkpoint)).map(\.title), ["Send Again"])
  }

  func testAnEndedOperationOffersSendAgainOnly() {
    let refused = UploadCheckpoint(chunkSizeBytes: 1, control: .failed)
    XCTAssertEqual(uploadActions(for: makeEntry(state: .confirmed, import: .cancelled)).map(\.title), ["Send Again"])
    for ended in [BackendImportPresentation.failed, .cancelled] {
      let entry = makeEntry(state: .queued, checkpoint: refused, import: ended)
      XCTAssertEqual(uploadActions(for: entry).map(\.title), ["Send Again"])
    }
  }

  func testACompletedImportOffersNoAction() {
    XCTAssertTrue(uploadActions(for: makeEntry(state: .confirmed, import: .importedComplete)).isEmpty)
  }

  private let coordinator = AgentMenuCoordinator()

  private func uploadActions(for entry: JournalEntry) -> [NSMenuItem] {
    let menu = AgentMenu.make(coordinator: coordinator, uploadStatus: UploadQueueStatus(entries: [entry]))
    return menu.items.first { $0.tag == AgentMenu.uploadControlsItemTag }?.submenu?.items ?? []
  }

  private func makeEntry(
    state: JournalState, checkpoint: UploadCheckpoint? = nil, import presentation: BackendImportPresentation? = nil
  ) -> JournalEntry {
    let digest = String(repeating: "c", count: 64)
    let operationID = UUID()
    return JournalEntry(
      id: UUID(),
      fingerprint: ArchiveFingerprint(sha256Hex: digest, byteSize: 1),
      idempotencyKey: "ratatoskr-export-agent/sha256/\(digest)",
      routing: appFixtureRouting(),
      state: state,
      operationID: operationID,
      uploadCheckpoint: checkpoint,
      backendImport: presentation.map {
        BackendImportObservation(operationID: operationID, presentation: $0, observedAt: Date(timeIntervalSince1970: 0))
      }
    )
  }
}
