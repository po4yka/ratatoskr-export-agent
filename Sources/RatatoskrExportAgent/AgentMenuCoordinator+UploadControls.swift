import AgentCore
import AppKit

/// The actions of the Uploads submenu.
extension AgentMenuCoordinator {
  @objc
  func pauseUploadSelected(_ sender: NSMenuItem) {
    performUploadControl(sender) { queue, id in try await queue.pause(entryID: id) }
  }

  @objc
  func retryUploadSelected(_ sender: NSMenuItem) {
    performUploadControl(sender) { queue, id in try await queue.retryNow(entryID: id) }
  }

  @objc
  func cancelUploadSelected(_ sender: NSMenuItem) {
    performUploadControl(sender) { queue, id in try await queue.cancel(entryID: id) }
  }

  @objc
  func sendAgainSelected(_ sender: NSMenuItem) {
    performUploadControl(sender) { queue, id in try await queue.sendAgain(entryID: id) }
  }

  private func performUploadControl(
    _ sender: NSMenuItem,
    operation: @escaping @Sendable (UploadQueue, UUID) async throws -> Void
  ) {
    guard let queue = graph?.queue, let id = sender.representedObject as? UUID else {
      presentUploadControlFailure()
      return
    }
    Task {
      do {
        try await operation(queue, id)
      } catch SendAgainError.archiveMissing {
        presentArchiveMissing()
      } catch {
        presentUploadControlFailure()
      }
    }
  }

  private func presentUploadControlFailure() {
    let alert = NSAlert()
    alert.messageText = "The upload could not be updated."
    alert.informativeText = "Refresh the menu and try again."
    alert.alertStyle = .warning
    alert.runModal()
  }

  private func presentArchiveMissing() {
    let alert = NSAlert()
    alert.messageText = "This archive cannot be sent again."
    alert.informativeText = "The copy that the agent kept of it is gone."
    alert.alertStyle = .warning
    alert.runModal()
  }
}
