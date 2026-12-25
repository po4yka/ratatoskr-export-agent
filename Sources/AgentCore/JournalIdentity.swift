import Foundation

enum JournalIdentity {
  static func isValid(_ fingerprint: ArchiveFingerprint) -> Bool {
    fingerprint.byteSize >= 0 && fingerprint.sha256Hex.count == 64 &&
      fingerprint.sha256Hex.allSatisfy { $0.isHexDigit && !$0.isUppercase }
  }

  /// The first round keeps the bare digest key, so an entry from before the rounds stays valid.
  static func idempotencyKey(for fingerprint: ArchiveFingerprint, round: Int = 1) -> String {
    let key = "ratatoskr-export-agent/sha256/\(fingerprint.sha256Hex)"
    return round == 1 ? key : "\(key)/round-\(round)"
  }

  static func matches(_ entry: JournalEntry) -> Bool {
    isValid(entry.fingerprint) && entry.round >= 1 &&
      entry.idempotencyKey == idempotencyKey(for: entry.fingerprint, round: entry.round) &&
      entry.routing.classification.provider.rawValue == entry.routing.provider.rawValue &&
      (entry.uploadCheckpoint == nil || (entry.uploadCheckpoint!.chunkSizeBytes > 0 && entry.uploadCheckpoint!.attemptCount >= 0))
  }
}
