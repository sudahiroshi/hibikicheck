import Foundation

/// `UploadClient` の実装（spec 9.3）。
///
/// 要求の組み立てと応答の読み取りだけを行い、通信そのものは `UploadTransport` に任せる。
/// Apps Script から Cloud Run へ移っても（spec 10.4）このファイルは変わらない。
struct HTTPUploadClient: UploadClient {
  /// 送信先（設定 JSON の `api_url`）。未設定なら送信しない。
  let apiURL: URL?
  /// 通信の実体。
  let transport: any UploadTransport

  /// 送信先と通信の実体を指定して作る。
  init(apiURL: URL?, transport: any UploadTransport = ForegroundUploadTransport()) {
    self.apiURL = apiURL
    self.transport = transport
  }

  // MARK: - UploadClient

  func verifyCode(_ code: String) async throws -> CodeVerification {
    let response = try await send(["action": "verifyCode", "code": code])
    return CodeVerification(
      isValid: response["valid"] as? Bool ?? false,
      facilityName: response["facility_name"] as? String)
  }

  func uploadFile(_ request: FileUploadRequest) async throws -> UploadOutcome {
    let data: Data
    do {
      data = try Data(contentsOf: request.fileURL)
    } catch {
      throw UploadError.transport(reason: "ファイルを読めません: \(error)")
    }
    let response = try await send([
      "action": "uploadFile",
      "code": request.code,
      "session_id": request.sessionID.uuidString,
      "room_id": request.roomID.uuidString,
      "room_name": request.roomName,
      "upload_id": request.uploadID.uuidString,
      "file_name": request.fileName,
      "sha256": request.sha256,
      "size": data.count,
      "content_type": request.contentType,
      "data_base64": data.base64EncodedString(),
    ])
    if response[Self.statusKey] as? String == Self.duplicateStatus { return .duplicate }
    return .accepted(fileID: response["file_id"] as? String)
  }

  func uploadSession(
    code: String, sessionID: UUID, uploadID: UUID, fileNames: [String], metadata: Data
  ) async throws -> SessionUploadOutcome {
    // `metadata` は `session.json` そのもの（spec 7.3）。要求に入れ子で載せる。
    guard let object = try? JSONSerialization.jsonObject(with: metadata) else {
      throw UploadError.transport(reason: "session.json を読めません")
    }
    let response = try await send([
      "action": "uploadSession",
      "code": code,
      "session_id": sessionID.uuidString,
      "upload_id": uploadID.uuidString,
      "files": fileNames,
      "metadata": object,
    ])
    return SessionUploadOutcome(isComplete: response["complete"] as? Bool ?? false)
  }

  func requestDeletion(_ request: DeletionRequest) async throws -> Date {
    var body: [String: Any] = [
      "action": "requestDeletion",
      "code": request.code,
      "request_id": request.requestID.uuidString,
      "scope": request.scope.rawValue,
      "session_ids": request.sessionIDs.map(\.uuidString),
    ]
    if let reason = request.reason, !reason.isEmpty { body["reason"] = reason }
    let response = try await send(body)
    guard let text = response["received_at"] as? String,
      let date = Self.makeTimestampFormatter().date(from: text)
    else { return Date() }
    return date
  }

  func deletionStatus(code: String, requestIDs: [UUID]) async throws -> [UUID: DeletionState] {
    let response = try await send([
      "action": "getDeletionStatus",
      "code": code,
      "request_ids": requestIDs.map(\.uuidString),
    ])
    let statuses = response["statuses"] as? [String: String] ?? [:]
    return statuses.reduce(into: [:]) { result, pair in
      guard let id = UUID(uuidString: pair.key), let state = DeletionState(rawValue: pair.value)
      else { return }
      result[id] = state
    }
  }

  // MARK: - 送受信

  private static let statusKey = "status"
  private static let duplicateStatus = "duplicate"

  /// サーバーが返す時刻の形（Apps Script の `Utilities.formatDate` に合わせる）。
  ///
  /// `ISO8601DateFormatter` は `Sendable` ではないので、使うたびに作る。
  private static func makeTimestampFormatter() -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
  }

  /// 要求を送り、応答の中身を返す。`error` の応答は `UploadError` として投げる。
  private func send(_ body: [String: Any]) async throws -> [String: Any] {
    guard let apiURL else { throw UploadError.apiURLNotConfigured }
    let data: Data
    do {
      data = try JSONSerialization.data(withJSONObject: body)
    } catch {
      throw UploadError.transport(reason: "要求を組み立てられません: \(error)")
    }
    let responseData = try await transport.send(data, to: apiURL)
    return try Self.decode(responseData)
  }

  /// 応答の JSON を読む。`error` なら対応する `UploadError` を投げる。
  static func decode(_ data: Data) throws -> [String: Any] {
    guard let object = try? JSONSerialization.jsonObject(with: data),
      let response = object as? [String: Any]
    else {
      // Apps Script が HTML のエラーページを返すことがある（デプロイの設定ミスなど）。
      // 通信の失敗として扱い、再試行の対象にする。
      throw UploadError.transport(reason: "応答が JSON ではありません")
    }
    guard response[statusKey] as? String != "error" else {
      let code = response["error_code"] as? String ?? "unknown"
      let message = response["message"] as? String ?? ""
      throw error(code: code, message: message)
    }
    return response
  }

  /// サーバーの `error_code` を `UploadError` に直す（spec 9.1）。
  static func error(code: String, message: String) -> UploadError {
    switch code {
    case "invalid_code": .invalidCode
    case "checksum_mismatch": .checksumMismatch
    default: .server(code: code, message: message)
    }
  }
}
