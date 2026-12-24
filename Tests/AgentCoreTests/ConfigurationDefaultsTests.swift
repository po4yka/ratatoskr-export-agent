import AgentCore
import Foundation
import XCTest

final class ConfigurationDefaultsTests: XCTestCase {
  func testMissingFileYieldsDefaults() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "missing-\(UUID().uuidString)")
    let configuration = try AgentConfiguration.load(from: url)
    XCTAssertNil(configuration.backendBaseURL)
    XCTAssertEqual(configuration.maxArchiveBytes, 10_737_418_240)
    XCTAssertEqual(configuration.maxConcurrentUploads, 2)
  }

  /// Edge takes at most 10000 chunks for each upload and at most 16 MiB for each chunk.
  func testTheLargestArchiveStaysWellBelowTheChunkLimitOfEdge() {
    let configuration = AgentConfiguration.defaultValue
    let chunks = (configuration.maxArchiveBytes + configuration.uploadChunkBytes - 1) / configuration.uploadChunkBytes
    XCTAssertLessThanOrEqual(chunks, 5000)
    XCTAssertLessThanOrEqual(configuration.uploadChunkBytes, 16 * 1_048_576)
    XCTAssertLessThanOrEqual(configuration.uploadChunkBytes, configuration.maxUploadBytesPerSecond)
  }

  func testTheFolderWatcherHasTheSameDefaultLimit() {
    XCTAssertEqual(
      CoordinatorConfiguration.defaultValue.maxArchiveBytes, AgentConfiguration.defaultValue.maxArchiveBytes
    )
  }
}
