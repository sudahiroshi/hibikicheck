import Foundation

/// 端末内の保存と再開（spec 8、16.1）。
///
/// 実装は段階 3 で作る。保存先は Application Support の `Sessions/{session_id}/`。
protocol SessionStore: Sendable {
  /// セッションのファイルを置く場所を返す（無ければ作る）。
  func directory(for sessionID: UUID) throws -> URL

  /// 進行中のセッションの状態を保存する（画面遷移ごとに呼ぶ、spec 8.2）。
  func save(_ session: StoredSession) async throws

  /// 未完了のセッション。起動時に「続きから再開」を出すために使う（spec 8.2）。
  func unfinishedSession() async throws -> StoredSession?

  /// 測定履歴に出す概要の一覧（spec 6.14）。送信状態の表示と削除依頼に使う。
  func summaries() async throws -> [SessionSummary]

  /// セッションを破棄する（練習モード、再開しない選択）。
  func discard(sessionID: UUID) async throws

  /// 送信済みのセッションの音声ファイルを消す（spec 8.1）。概要は残す。
  func deleteAudioFiles(uploadedBefore date: Date) async throws
}

/// 保存されたセッション。
///
/// 中身のデータモデル（spec 7.3）は段階 3 で定義する。この段階では、
/// 保存・再開に必要な最小限の形だけを決めておく。
struct StoredSession: Equatable, Sendable {
  var sessionID: UUID
  /// `session.json` の内容（spec 7.3）。
  var metadata: Data
  /// 画面の進行状態（spec 8.2）。完了していれば `nil`。
  var progress: Data?
  var updatedAt: Date
}

/// 履歴と削除依頼に使う概要（spec 8.1）。
struct SessionSummary: Equatable, Sendable, Identifiable {
  var id: UUID { sessionID }
  var sessionID: UUID
  var facilityName: String
  var roomName: String
  var measuredAt: Date
  var uploadState: UploadState
  /// 中音域平均の T20 [s]（spec 5.6）。無効なら `nil`。
  var midFrequencyT20S: Double?
  var isPractice: Bool
}

/// 送信状態の表示（spec 6.13）。
enum UploadState: String, Equatable, Sendable {
  /// 未送信（後で自動的に再試行する）。
  case pending
  /// 送信中。
  case uploading
  /// 完了。
  case completed
}

/// 保存の失敗。
enum SessionStoreError: Error, Equatable {
  case directoryCreationFailed(path: String)
  case notFound(sessionID: UUID)
  case ioFailed(reason: String)
}
