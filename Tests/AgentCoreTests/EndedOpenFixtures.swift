import Foundation
@testable import AgentCore

extension EndedOpenTests {
  func endedScenario(
    operation: (Int, String), code: String = "platform.ai_archive.ended"
  ) throws -> PlatformArchiveScenario {
    let scenario = try PlatformArchiveScenario.make(asksOperations: true)
    end(scenario, operation: operation, code: code)
    return scenario
  }

  /// Every open is refused, and the operation route gives this answer.
  func end(
    _ scenario: PlatformArchiveScenario, operation: (Int, String), code: String = "platform.ai_archive.ended"
  ) {
    scenario.server.override { request in
      let path = request.url?.path ?? ""
      if path.hasPrefix("/v1/operations/") { return (operation.0, Data(operation.1.utf8)) }
      guard path.hasSuffix("/uploads") else { return nil }
      return (409, Data(#"{"code":"\#(code)","message":"The operation is over.","retryable":false}"#.utf8))
    }
  }

  static func imported(status: String, completeness: String) -> String {
    let archive = "00000000-0000-0000-0000-000000000321"
    return """
      {"status":"\(status)","results":[{"result_kind":"ai_archive.import","target":"ai_archive:\(archive)",
      "ai_archive_import_summary":{"ai_archive_id":"\(archive)","provider":"chatgpt",
      "completeness":"\(completeness)","conversation_count":1,"message_count":1,"asset_count":0,
      "gap_count":\(completeness == "complete" ? 0 : 2),"warning_count":0}}]}
      """
  }
}

struct FixedOperation: BackendOperationPolling {
  let answer: String
  func fetchOperation(_: UUID) async throws -> Data { Data(answer.utf8) }
}
