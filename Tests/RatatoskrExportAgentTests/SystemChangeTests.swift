import Network
import XCTest

@testable import RatatoskrExportAgent

final class SystemChangeTests: XCTestCase {
  func testOnlyAnUnsatisfiedPathIsOffline() {
    XCTAssertEqual(SystemChange(.satisfied), .online)
    // For example a VPN on demand: the next request can bring the path up, so holding the uploads would keep it down.
    XCTAssertEqual(SystemChange(.requiresConnection), .online)
    XCTAssertEqual(SystemChange(.unsatisfied), .offline)
  }
}
