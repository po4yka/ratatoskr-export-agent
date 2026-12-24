import Foundation

extension JournalFile {
  static func append(
    _ record: JournalRecord,
    to url: URL,
    write: (Data, FileHandle) throws -> Void = writeDurably(_:to:)
  ) throws {
    let line = try encodedLine(for: record)
    if !FileManager.default.fileExists(atPath: url.path) {
      FileManager.default.createFile(
        atPath: url.path,
        contents: nil,
        attributes: [.posixPermissions: 0o600]
      )
    }
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    let end = try handle.seekToEnd()
    do {
      try write(line, handle)
    } catch {
      // A partial record would join the next one, and the journal would stop at the next launch.
      try? handle.truncate(atOffset: end)
      throw error
    }
  }

  static func writeDurably(_ line: Data, to handle: FileHandle) throws {
    try handle.write(contentsOf: line)
    try handle.synchronize()
  }
}
