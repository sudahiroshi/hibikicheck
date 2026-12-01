import Foundation

@testable import ReverbMeter

/// 決めた応答を返す `UploadTransport`（テスト用）。
///
/// 受け取った要求も記録するので、送った順序と中身を確かめられる。
final class StubUploadTransport: UploadTransport, @unchecked Sendable {
  /// `action` ごとに返す応答（JSON の文字列）。
  private var responses: [String: [String]] = [:]
  /// `action` ごとに投げる失敗。
  private var failures: [String: any Error] = [:]
  private let lock = NSLock()
  private var recorded: [[String: Any]] = []

  /// 送られた要求（順番どおり）。
  var requests: [[String: Any]] { lock.withLock { recorded } }

  /// 送られた `action` の並び。
  var actions: [String] { requests.compactMap { $0["action"] as? String } }

  /// `action` に対する応答を並べて決める。2 回目以降は最後のものを繰り返す。
  func respond(to action: String, with responses: [String]) {
    lock.withLock { self.responses[action] = responses }
  }

  /// `action` に対して 1 つの応答を返す。
  func respond(to action: String, with response: String) {
    respond(to: action, with: [response])
  }

  /// `action` で失敗させる。
  func fail(_ action: String, with error: any Error) {
    lock.withLock { failures[action] = error }
  }

  /// 失敗させるのをやめる。
  func stopFailing(_ action: String) {
    lock.withLock { _ = failures.removeValue(forKey: action) }
  }

  func send(_ body: Data, to url: URL) async throws -> Data {
    let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    let action = object["action"] as? String ?? ""
    let response: String? = try lock.withLock {
      recorded.append(object)
      if let failure = failures[action] { throw failure }
      guard var queued = responses[action], !queued.isEmpty else { return nil }
      let next = queued.removeFirst()
      // 最後の 1 つは残し、以降の要求にも同じものを返す。
      responses[action] = queued.isEmpty ? [next] : queued
      return next
    }
    guard let response else {
      throw UploadError.transport(reason: "応答が決められていません: \(action)")
    }
    return Data(response.utf8)
  }
}

/// 応答を返さない `UploadClient`（送信しない場面のテスト用）。
struct NeverUploadClient: UploadClient {
  func verifyCode(_ code: String) async throws -> CodeVerification {
    throw UploadError.apiURLNotConfigured
  }
  func uploadFile(_ request: FileUploadRequest) async throws -> UploadOutcome {
    throw UploadError.apiURLNotConfigured
  }
  func uploadSession(
    code: String, sessionID: UUID, uploadID: UUID, fileNames: [String], metadata: Data
  ) async throws -> SessionUploadOutcome {
    throw UploadError.apiURLNotConfigured
  }
  func requestDeletion(_ request: DeletionRequest) async throws -> Date {
    throw UploadError.apiURLNotConfigured
  }
  func deletionStatus(code: String, requestIDs: [UUID]) async throws -> [UUID: DeletionState] {
    throw UploadError.apiURLNotConfigured
  }
}
