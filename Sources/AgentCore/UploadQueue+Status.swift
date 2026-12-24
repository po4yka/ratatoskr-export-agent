import Foundation

extension UploadQueue {
  func currentStatus(now: Date = Date()) -> UploadQueueStatus {
    UploadQueueStatus(entries: journal.entries, now: now, unsaved: Set(unsaved.keys))
  }

  func publishStatus() {
    publish(currentStatus())
  }

  func publish(_ status: UploadQueueStatus) {
    for continuation in statusContinuations.values {
      continuation.yield(status)
    }
  }

  func removeStatusContinuation(_ id: UUID) {
    statusContinuations[id] = nil
  }
}
