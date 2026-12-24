import Foundation

/// The time that the upload rate is measured against. A test replaces it, so that no test sleeps.
public struct UploadClock: Sendable {
  /// Time since a fixed origin. It never goes back.
  public let now: @Sendable () -> Duration
  /// Returns at the given time, or throws at once when the task is cancelled.
  public let sleepUntil: @Sendable (Duration) async throws -> Void

  public init(
    now: @escaping @Sendable () -> Duration,
    sleepUntil: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.now = now
    self.sleepUntil = sleepUntil
  }

  public static let continuous: UploadClock = {
    let clock = ContinuousClock()
    let origin = clock.now
    return UploadClock(
      now: { origin.duration(to: clock.now) },
      sleepUntil: { try await clock.sleep(until: origin.advanced(by: $0), tolerance: nil) }
    )
  }()
}
