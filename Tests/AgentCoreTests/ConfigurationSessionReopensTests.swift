import AgentCore
import Foundation
import XCTest

final class ConfigurationSessionReopensTests: XCTestCase {
  func testTheFileSetsTheNumberOfSessionReopens() throws {
    for value in [0, 5, 10] {
      XCTAssertEqual(try load(#", "maxSessionReopens": \#(value)"#).maxSessionReopens, value)
    }
  }

  func testAnOmittedFieldKeepsTheDefault() throws {
    XCTAssertEqual(try load("").maxSessionReopens, 3)
  }

  func testAValueOutsideTheRangeNamesTheFieldAndTheRange() throws {
    for value in [-1, 11] {
      XCTAssertThrowsError(try load(#", "maxSessionReopens": \#(value)"#)) { error in
        let text = String(describing: error)
        XCTAssertTrue(text.contains(#""maxSessionReopens" must be between 0 and 10, got \#(value)"#), text)
      }
    }
  }

  private func load(_ field: String) throws -> AgentConfiguration {
    let url = FileManager.default.temporaryDirectory.appending(path: "reopens-\(UUID().uuidString).json")
    try Data("""
    {"schemaVersion": 1, "maxArchiveBytes": 1000, "maxConcurrentUploads": 1,
     "uploadChunkBytes": 65536, "maxUploadBytesPerSecond": 1048576\(field)}
    """.utf8).write(to: url)
    return try AgentConfiguration.load(from: url)
  }
}
