import Foundation

/// 受信サーバーとのやり取り（spec 9.3、16.1）。
///
/// 実装は段階 8 で作る。Apps Script から Cloud Run へ移っても（spec 10.4）、
/// この protocol と送受信の形は変えない。
protocol UploadClient: Sendable {
  /// 参加コードを照合する（`verifyCode`）。
  func verifyCode(_ code: String) async throws -> CodeVerification

  /// ファイルを1つ送る（`uploadFile`）。
  func uploadFile(_ request: FileUploadRequest) async throws -> UploadOutcome

  /// セッションのメタデータを送って完了させる（`uploadSession`）。
  ///
  /// - Parameter metadata: `session.json` の内容（spec 7.3）。
  func uploadSession(
    code: String, sessionID: UUID, uploadID: UUID, fileNames: [String], metadata: Data
  ) async throws -> SessionUploadOutcome

  /// 削除依頼を送る（`requestDeletion`、spec 11）。
  func requestDeletion(_ request: DeletionRequest) async throws -> Date

  /// 削除依頼の状態を問い合わせる（`getDeletionStatus`）。
  func deletionStatus(code: String, requestIDs: [UUID]) async throws -> [UUID: DeletionState]
}

/// 参加コードの照合結果。
struct CodeVerification: Equatable, Sendable {
  var isValid: Bool
  /// 登録済みの場合の施設名。
  var facilityName: String?
}

/// 1ファイルの送信（spec 9.2、9.3）。
struct FileUploadRequest: Equatable, Sendable {
  var code: String
  var sessionID: UUID
  /// 部屋の識別子。保存先フォルダを決めるために載せる（spec 9.3）。
  var roomID: UUID
  /// 部屋の名前。同上。
  var roomName: String
  var uploadID: UUID
  var fileName: String
  /// 送信するファイルの場所。本文には Base64 で載せる。
  var fileURL: URL
  /// ファイルの SHA-256（16 進）。サーバーが照合する。
  var sha256: String
  var contentType: String
}

/// 送信の結果。サーバーが `duplicate` を返した場合も成功として扱う（spec 9.2）。
enum UploadOutcome: Equatable, Sendable {
  case accepted(fileID: String?)
  case duplicate
}

/// セッション送信の結果。
struct SessionUploadOutcome: Equatable, Sendable {
  /// すべてのファイルが受信済みか（spec 9.3 の `complete`）。
  var isComplete: Bool
}

/// 削除依頼（spec 11）。
struct DeletionRequest: Equatable, Sendable {
  enum Scope: String, Equatable, Sendable, Codable {
    /// 選んだセッションだけ。
    case session
    /// その参加コードのすべてのデータ。
    case facility
  }

  var code: String
  var requestID: UUID
  var scope: Scope
  var sessionIDs: [UUID]
  var reason: String?
}

/// 削除依頼の状態（spec 10.2、11）。
enum DeletionState: String, Equatable, Sendable, Codable {
  /// 受付済み。
  case received
  /// 対応済み。
  case handled
}

/// 送信の失敗（spec 9.1 の `error_code` に対応する）。
enum UploadError: Error, Equatable {
  /// 送信先 URL が設定されていない。
  case apiURLNotConfigured
  /// 参加コードが無効。
  case invalidCode
  /// SHA-256 が一致しない。
  case checksumMismatch
  /// 通信に失敗した（再試行の対象）。
  case transport(reason: String)
  /// サーバーが返したそのほかのエラー。
  case server(code: String, message: String)
}
