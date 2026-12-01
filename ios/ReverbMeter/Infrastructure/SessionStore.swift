import Foundation

/// 端末内の保存と再開（spec 8、16.1）。
///
/// 保存先は Application Support 内の `Sessions/{session_id}/`。
protocol SessionStore: Sendable {
  /// セッションのファイルを置く場所を返す（無ければ作る）。
  func directory(for sessionID: UUID) throws -> URL

  /// セッションと進行状態を保存する（画面遷移ごとに呼ぶ、spec 8.2）。
  ///
  /// - Parameter progress: 進行中なら現在の画面。完了した場合は `nil` を渡す。
  func save(_ session: Session, progress: SessionProgress?) async throws

  /// 未完了のセッション。起動時に「続きから再開」を出すために使う（spec 8.2）。
  func unfinished() async throws -> (session: Session, progress: SessionProgress)?

  /// 測定履歴に出す概要の一覧（spec 6.14）。
  func summaries() async throws -> [SessionSummary]

  /// セッションを破棄する（練習モード、再開しない選択）。
  func discard(sessionID: UUID) async throws

  /// 保存してある `session.json` の中身。`uploadSession` に載せる（spec 9.3）。
  func sessionData(for sessionID: UUID) throws -> Data

  /// 送信の計画と途中経過を読む（spec 9.2）。まだ作っていなければ `nil`。
  func uploadRecord(for sessionID: UUID) async throws -> UploadRecord?

  /// 送信の計画と途中経過を保存する。
  func saveUploadRecord(_ record: UploadRecord, for sessionID: UUID) async throws

  /// 送信が終わっていないセッション（spec 9.2）。
  ///
  /// 送信の計画（`uploadRecord`）があり、まだ完了していないもの。計画は測定を終えて
  /// から作るので、測定の途中のセッションは含まれない。
  func pendingUploads() async throws -> [Session]

  /// 送信が完了してから一定期間が過ぎたセッションの音声ファイルを消す（spec 8.1）。
  ///
  /// 概要（`session.json`）は削除依頼と履歴のために残す。
  ///
  /// - Parameter date: この時刻より前に送信が完了したものが対象。
  func deleteAudioFiles(completedBefore date: Date) async throws
}

/// 画面の進行状態（spec 8.2）。
struct SessionProgress: Equatable, Sendable, Codable {
  /// 現在の画面。
  var step: FlowStep
  /// 保存した時刻。
  var updatedAt: Date

  /// 各項目を指定して作る。
  init(step: FlowStep, updatedAt: Date = Date()) {
    self.step = step
    self.updatedAt = updatedAt
  }
}

/// 履歴と削除依頼に使う概要（spec 8.1）。
struct SessionSummary: Equatable, Sendable, Identifiable {
  var id: UUID { sessionID }
  /// セッションの識別子。
  var sessionID: UUID
  /// 施設名。
  var facilityName: String
  /// 参加コード。削除依頼の宛先を決めるのに使う（spec 11）。
  var participationCode: String
  /// 部屋名。
  var roomName: String
  /// 測定した日時。
  var measuredAt: Date
  /// 送信状態。
  var uploadState: UploadState
  /// 中音域平均の T20 [s]（spec 5.6）。無効なら `nil`。
  var midFrequencyT20S: Double?
  /// 練習モードのデータか。
  var isPractice: Bool

  /// 各項目を指定して作る。
  init(
    sessionID: UUID, facilityName: String, participationCode: String = "", roomName: String,
    measuredAt: Date, uploadState: UploadState, midFrequencyT20S: Double?, isPractice: Bool
  ) {
    self.sessionID = sessionID
    self.facilityName = facilityName
    self.participationCode = participationCode
    self.roomName = roomName
    self.measuredAt = measuredAt
    self.uploadState = uploadState
    self.midFrequencyT20S = midFrequencyT20S
    self.isPractice = isPractice
  }

  /// セッションから作る。
  init(session: Session, uploadState: UploadState) {
    self.init(
      sessionID: session.sessionID,
      facilityName: session.facility.name,
      participationCode: session.participationCode,
      roomName: session.room.name,
      measuredAt: session.createdAt,
      uploadState: uploadState,
      midFrequencyT20S: session.summary?.t20Mid,
      isPractice: session.practice)
  }
}

/// 送信状態の表示（spec 6.13）。
enum UploadState: String, Equatable, Sendable, Codable {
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
