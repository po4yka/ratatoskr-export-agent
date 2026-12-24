import Network

/// A change of the Mac that stops the uploads or lets them go on.
enum SystemChange: Sendable {
  case willSleep
  case didWake
  case offline
  case online

  /// `requiresConnection` is not offline: the next request can bring such a path up, for example a VPN on demand.
  init(_ status: NWPath.Status) {
    self = status == .unsatisfied ? .offline : .online
  }
}
