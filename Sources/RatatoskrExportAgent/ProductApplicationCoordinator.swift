import AgentCore
import AppKit
import Network

/// A change of the Mac that stops the uploads or lets them go on.
private enum SystemChange: Sendable {
  case willSleep
  case didWake
  case offline
  case online
}

@MainActor
final class ProductApplicationCoordinator: NSObject, NSApplicationDelegate {
  private var graph: ProductRuntimeGraph?
  private var statusBinding: UploadMenuStatusBinding?
  private var timer: Timer?
  private var observers: [NSObjectProtocol] = []
  private let networkMonitor = NWPathMonitor()
  private var changeTask: Task<Void, Never>?

  func applicationDidFinishLaunching(_: Notification) {
    Task {
      do {
        let graph = try await ProductRuntimeFactory.make()
        self.graph = graph
        installProductRuntime(graph)
        if let menu = installedAgentMenu() {
          statusBinding = UploadMenuStatusBinding(
            menu: menu, updates: await graph.queue.statusUpdates())
          AgentMenu.apply(importEntries: graph.journal.entries, to: menu)
        }
        installLifecycleTriggers()
        await graph.runtime.start()
        refreshImportStatus()
        await refreshVaultStatus()
      } catch {
        presentRuntimeFailure()
      }
    }
  }

  func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
    guard let runtime = graph?.runtime else { return .terminateNow }
    Task {
      // Before the runtime, which first waits for the reconciliation in progress.
      await graph?.queue.interrupt(.shutdown)
      await runtime.stop()
      NSApplication.shared.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  private func installLifecycleTriggers() {
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
      Task { await self?.reconcileAndRefresh() }
    }
    // One consumer handles the changes in their order: an old "offline" after a new "online" would hold every upload.
    let (changes, continuation) = AsyncStream.makeStream(of: SystemChange.self)
    changeTask = Task { [weak self] in
      for await change in changes { await self?.handle(change) }
    }
    let sleepChanges: [(Notification.Name, SystemChange)] = [
      (NSWorkspace.willSleepNotification, .willSleep),
      (NSWorkspace.didWakeNotification, .didWake),
      (NSWorkspace.screensDidWakeNotification, .didWake),
    ]
    for (name, change) in sleepChanges {
      observers.append(
        NSWorkspace.shared.notificationCenter.addObserver(
          forName: name, object: nil, queue: .main
        ) { _ in continuation.yield(change) })
    }
    networkMonitor.pathUpdateHandler = { path in
      continuation.yield(path.status == .satisfied ? .online : .offline)
    }
    networkMonitor.start(queue: DispatchQueue(label: "ratatoskr.export-agent.network"))
  }

  private func handle(_ change: SystemChange) async {
    guard let queue = graph?.queue else { return }
    switch change {
    case .willSleep: return await queue.interrupt(.sleep)
    case .offline: return await queue.interrupt(.networkLoss)
    case .didWake: await queue.resume(.sleep)
    case .online: await queue.resume(.networkLoss)
    }
    Task { await reconcileAndRefresh() }
  }

  private func reconcileAndRefresh() async {
    guard let graph else { return }
    await graph.refreshFolders()
    await graph.runtime.reconcile()
    refreshImportStatus()
    await refreshVaultStatus()
  }

  private func refreshVaultStatus() async {
    guard let graph else { return }
    let rows = await graph.vaults.statusRows()
    guard let menu = installedAgentMenu() else { return }
    AgentMenu.apply(vaultRows: rows, to: menu)
  }

  private func refreshImportStatus() {
    guard let graph, let menu = installedAgentMenu() else { return }
    AgentMenu.apply(importEntries: graph.journal.entries, to: menu)
  }

  private func presentRuntimeFailure() {
    let alert = NSAlert()
    alert.messageText = "Ratatoskr Export Agent could not start."
    alert.informativeText = "Open Diagnostics after repairing the local configuration."
    alert.alertStyle = .critical
    alert.runModal()
  }
}
