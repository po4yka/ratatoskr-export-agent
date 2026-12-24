import Foundation

/// The caps that all uploads of the queue share: how many run at once, and how many bytes they send in a second.
public actor UploadAdmissionLimiter {
  public nonisolated let maximumActive: Int
  nonisolated let clock: UploadClock
  private let bytesPerSecond: Int
  /// When the bytes that are already admitted are paid for. Time without an upload earns no credit.
  private var nextStart = Duration.zero

  public init(maximumActive: Int, bytesPerSecond: Int, clock: UploadClock = .continuous) {
    self.maximumActive = maximumActive
    self.bytesPerSecond = bytesPerSecond
    self.clock = clock
  }

  /// Returns when these bytes may go out. A cancelled task leaves at once and gives its share back.
  public func admit(bytes: Int) async throws {
    try Task.checkCancellation()
    let now = clock.now()
    let start = max(now, nextStart)
    let cost = Duration.seconds(Double(bytes) / Double(bytesPerSecond))
    nextStart = start + cost
    guard start > now else { return }
    do {
      try await clock.sleepUntil(start)
      try Task.checkCancellation()
    } catch {
      nextStart -= cost
      throw error
    }
  }
}
