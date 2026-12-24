import Network

/// A change of the Mac that stops the uploads or lets them go on.
enum SystemChange: Sendable {
  case willSleep
  case didWake
  case offline
  case online

  init(_ status: NWPath.Status) {
    self = status == .satisfied ? .online : .offline
  }
}
