import Foundation

public struct InboxRuntimeComponent: OperationalRuntimeComponent {
  private let watcher: InboxWatchCoordinator

  public init(watcher: InboxWatchCoordinator) { self.watcher = watcher }
  public func start() async { await watcher.start() }
  public func reconcile() async { await watcher.reconcile() }
  public func stop() async { await watcher.stop() }
}

public struct UploadRuntimeComponent: OperationalRuntimeComponent {
  private let queue: UploadQueue

  public init(queue: UploadQueue) { self.queue = queue }
  public func start() async { await queue.resume(.shutdown) }
  /// Only starts the pass: a large archive can take hours, and the runtime must go on scanning and polling.
  public func reconcile() async { await queue.startPass() }
  public func stop() async { await queue.interrupt(.shutdown) }
}

public struct ReminderRuntimeComponent: OperationalRuntimeComponent {
  private let watcher: InboxWatchCoordinator
  private let reminders: WatchedItemReminderCoordinator

  public init(
    watcher: InboxWatchCoordinator,
    reminders: WatchedItemReminderCoordinator
  ) {
    self.watcher = watcher
    self.reminders = reminders
  }

  public func start() async {}
  public func reconcile() async {
    let observations = await watcher.reminderObservations()
    _ = try? await reminders.evaluate(observations, at: Date())
  }
  public func stop() async {}
}

public final class BackendImportRuntimeComponent: OperationalRuntimeComponent, @unchecked Sendable {
  private let journal: LocalArchiveJournal
  private let poller: BackendImportPollCoordinator
  private let notifications: ImportNotificationCoordinator

  public init(
    journal: LocalArchiveJournal,
    poller: BackendImportPollCoordinator,
    notifications: ImportNotificationCoordinator
  ) {
    self.journal = journal
    self.poller = poller
    self.notifications = notifications
  }

  public func start() async {}

  public func reconcile() async {
    // The queue can already know the end of an uploaded entry. It still needs its notice and its last state.
    let candidates = journal.entries.filter { $0.operationID != nil && $0.state == .uploaded }
    for entry in candidates {
      if let updated = await poller.refresh(entryID: entry.id),
        updated.backendImport?.presentation.isTerminal == true
      {
        _ = await notifications.notifyIfNeeded(entryID: entry.id)
        if updated.state == .uploaded {
          _ = try? journal.advance(entryID: entry.id, to: .confirmed)
        }
      }
    }
  }

  public func stop() async {}
}
