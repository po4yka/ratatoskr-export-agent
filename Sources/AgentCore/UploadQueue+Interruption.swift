import Foundation

/// Why the agent itself holds every upload. The holds are independent: uploads go on when the last one ends.
public enum UploadInterruption: Hashable, Sendable {
  case sleep
  case networkLoss
  case shutdown
}

public extension UploadQueue {
  func interrupt(_: UploadInterruption) async {}

  func resume(_: UploadInterruption) {}
}
