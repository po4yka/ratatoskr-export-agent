import Foundation

/// The agent's typed local configuration, document schema version 1.
///
/// Fields map one-to-one onto the JSON configuration document. Loading
/// applies documented defaults when the file does not exist and rejects
/// documents that deviate from the schema instead of guessing. Watched
/// folders are owned by the per-folder preferences registry, not here.
public struct AgentConfiguration: Equatable, Sendable {
  /// Base URL of the Ratatoskr Platform API. Nil while unconfigured.
  public var backendBaseURL: URL?

  /// Largest archive accepted for upload, in bytes. The 10 GiB default equals Platform's default
  /// archive ceiling; a Platform that still answers 413 stops automatic retry for that archive.
  public var maxArchiveBytes: Int

  /// Maximum number of simultaneous uploads.
  public var maxConcurrentUploads: Int

  /// Fixed receipt-protocol chunk size used for streamed archive bodies.
  public var uploadChunkBytes: Int

  /// The rate that all uploads together keep, in bytes per second of real time.
  public var maxUploadBytesPerSecond: Int

  /// Maximum total bytes the immutable local archive store may hold.
  public var maxArchiveStoreBytes: Int

  /// How many times one entry may open a new session after Platform dropped the old one (404 on status, chunk or
  /// finalize); the next drop fails the entry.
  public var maxSessionReopens: Int

  /// Documented defaults applied when no configuration file exists: no
  /// backend URL yet, a 10 GiB archive ceiling, and up to two concurrent
  /// uploads.
  /// Documented default store budget applied when the field is absent.
  public static let defaultMaxArchiveStoreBytes = 20 * 1024 * 1024 * 1024
  public static let defaultMaxArchiveBytes = 10 * 1024 * 1024 * 1024
  /// 2560 chunks for the largest archive; Edge takes at most 10000 (docs/specs/resumable-archive-upload.md).
  public static let defaultUploadChunkBytes = 4 * 1_048_576
  public static let defaultMaxSessionReopens = 3
  public static let maximumSessionReopens = 10
  public static let defaultMaxUploadBytesPerSecond = 8 * 1_048_576
  public static let minimumUploadChunkBytes = 65536
  public static let maximumUploadChunkBytes = 16 * 1_048_576
  public static let maximumUploadBytesPerSecond = 128 * 1_048_576

  public static let defaultValue = AgentConfiguration(
    backendBaseURL: nil,
    maxArchiveBytes: Self.defaultMaxArchiveBytes,
    maxConcurrentUploads: 2,
    uploadChunkBytes: Self.defaultUploadChunkBytes,
    maxUploadBytesPerSecond: Self.defaultMaxUploadBytesPerSecond,
    maxArchiveStoreBytes: Self.defaultMaxArchiveStoreBytes,
    maxSessionReopens: Self.defaultMaxSessionReopens
  )

  public init(
    backendBaseURL: URL? = nil,
    maxArchiveBytes: Int = 0,
    maxConcurrentUploads: Int = 0,
    uploadChunkBytes: Int = AgentConfiguration.defaultUploadChunkBytes,
    maxUploadBytesPerSecond: Int = AgentConfiguration.defaultMaxUploadBytesPerSecond,
    maxArchiveStoreBytes: Int = 0,
    maxSessionReopens: Int = AgentConfiguration.defaultMaxSessionReopens
  ) {
    self.backendBaseURL = backendBaseURL
    self.maxArchiveBytes = maxArchiveBytes
    self.maxConcurrentUploads = maxConcurrentUploads
    self.uploadChunkBytes = uploadChunkBytes
    self.maxUploadBytesPerSecond = maxUploadBytesPerSecond
    self.maxArchiveStoreBytes = maxArchiveStoreBytes
    self.maxSessionReopens = maxSessionReopens
  }

  /// Loads the configuration document at the given file URL.
  ///
  /// A missing file yields the documented defaults rather than an error,
  /// so a fresh installation starts with safe budgets. Present documents
  /// must declare schema version 1 before any other field is read;
  /// further field-level rules land with the following validation pairs.
  public static func load(from fileURL: URL) throws -> AgentConfiguration {
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      return .defaultValue
    }
    let data = try Data(contentsOf: fileURL)
    let document: RawDocument
    do {
      document = try JSONDecoder().decode(RawDocument.self, from: data)
    } catch let rejection as DocumentRejection {
      throw ConfigurationLoadError(fileURL: fileURL, reason: rejection)
    }
    return AgentConfiguration(
      backendBaseURL: document.backendBaseURL,
      maxArchiveBytes: document.maxArchiveBytes,
      maxConcurrentUploads: document.maxConcurrentUploads,
      uploadChunkBytes: document.uploadChunkBytes,
      maxUploadBytesPerSecond: document.maxUploadBytesPerSecond,
      maxArchiveStoreBytes: document.maxArchiveStoreBytes
        ?? Self.defaultMaxArchiveStoreBytes,
      maxSessionReopens: document.maxSessionReopens ?? Self.defaultMaxSessionReopens
    )
  }
}

public struct ConfigurationLoadError: Error, CustomStringConvertible, Sendable {
  public let fileURL: URL
  let reason: DocumentRejection

  public var description: String {
    "\(fileURL.path): \(reason)"
  }
}
