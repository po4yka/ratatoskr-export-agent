import Foundation

/// Deterministic bounded retry timing for retryable transfer failures.
public struct UploadRetryPolicy: Sendable {
  public let initialDelay: TimeInterval
  public let maximumDelay: TimeInterval
  /// Consecutive retryable failures an entry survives; the next one fails it. At the default delays 24 attempts
  /// span about one day (XR-021 CONTRACTS.md section R5-05 rule 3).
  public let maximumAttempts: Int

  public init(initialDelay: TimeInterval = 5, maximumDelay: TimeInterval = 3600, maximumAttempts: Int = 24) {
    self.initialDelay = initialDelay
    self.maximumDelay = maximumDelay
    self.maximumAttempts = maximumAttempts
  }

  public func nextEligible(at now: Date, attempt: Int, retryAfter: TimeInterval? = nil) -> Date {
    let exponent = max(0, attempt - 1)
    let backoff = min(maximumDelay, initialDelay * pow(2, Double(exponent)))
    return now.addingTimeInterval(max(backoff, retryAfter ?? 0))
  }
}
