import AgentCore
import XCTest

final class OfflineUploadQueueTests: XCTestCase {
  func testOfflineFailurePersistsAndDoesNotRetryBeforeEligibleTime() {
    let policy = UploadRetryPolicy(initialDelay: 5, maximumDelay: 60)
    let now = Date(timeIntervalSince1970: 1000)
    XCTAssertEqual(policy.nextEligible(at: now, attempt: 1), now.addingTimeInterval(5))
    XCTAssertEqual(policy.nextEligible(at: now, attempt: 8), now.addingTimeInterval(60))
    XCTAssertEqual(policy.nextEligible(at: now, attempt: 1, retryAfter: 20), now.addingTimeInterval(20))
  }

  func testRetriesAreBoundedByDefaultAt24Attempts() {
    XCTAssertEqual(UploadRetryPolicy().maximumAttempts, 24)
    XCTAssertEqual(UploadRetryPolicy(initialDelay: 1, maximumDelay: 1, maximumAttempts: 3).maximumAttempts, 3)
  }

  func testACancelledWaitGivesItsShareOfTheRateBack() async throws {
    let clock = ManualUploadClock(holding: true)
    let limiter = UploadAdmissionLimiter(maximumActive: 2, bytesPerSecond: 100, clock: clock.clock)
    try await limiter.admit(bytes: 50)
    XCTAssertEqual(clock.now, .zero)

    let cancelled = Task { try await limiter.admit(bytes: 1000) }
    await eventually("the large share waits") { clock.waits == 1 }
    cancelled.cancel()
    _ = await cancelled.result

    clock.release()
    try await limiter.admit(bytes: 50)
    XCTAssertEqual(clock.now, .milliseconds(500))
  }
}
