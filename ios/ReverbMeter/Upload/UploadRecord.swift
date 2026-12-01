import Foundation

/// セッション 1 件の送信の計画と途中経過（spec 9.2）。
///
/// `Sessions/{session_id}/upload.json` に保存する。アプリが終了しても続きから送れるように、
/// **`upload_id` は一度決めたら変えない**。同じ `upload_id` を送り直すとサーバーが
/// `duplicate` を返すので、二重に保存されない（spec 10.3）。
struct UploadRecord: Equatable, Sendable, Codable {
  /// 送信状態（spec 6.13）。
  var state: UploadState
  /// 送るファイル。並びがそのまま送信の順になる（spec 9.2）。
  var files: [PlannedUpload]
  /// `uploadSession` に使う識別子。
  var sessionUploadID: UUID
  /// 最初に送り始めた時刻。
  var startedAt: Date?
  /// すべて送り終えた時刻。音声の自動削除の起点（spec 8.1）。
  var completedAt: Date?
  /// 連続して失敗した回数。バックオフの間隔を決める。
  var attempt: Int
  /// 次に試してよい時刻。
  var nextAttemptAt: Date?
  /// 再試行しても直らない失敗（参加コードが無効など）。
  var failure: UploadFailure?

  /// 送信前の計画を作る。
  ///
  /// - Parameters:
  ///   - fileNames: 端末内のファイル名（`session.json` は含めない）。
  ///   - participationCode: 送信名の接頭辞に使う（spec 7.2）。
  init(fileNames: [String], participationCode: String, sessionID: UUID) {
    state = .pending
    files = fileNames.map { name in
      PlannedUpload(
        name: name,
        uploadName: MeasurementFileNames.uploadName(
          name, participationCode: participationCode, sessionID: sessionID),
        uploadID: UUID())
    }
    sessionUploadID = UUID()
    attempt = 0
  }

  /// まだ送れていないファイル。
  var remaining: [PlannedUpload] { files.filter { !$0.isSent } }

  /// 送信済みのファイル数。
  var sentCount: Int { files.count(where: \.isSent) }

  /// 送信名の一覧。`uploadSession` の `files` に載せる（spec 9.3）。
  var uploadNames: [String] { files.map(\.uploadName) }

  /// いま送ってよいか。失敗で止まっている間と、次の試行時刻の前は送らない。
  func isReady(at now: Date) -> Bool {
    guard failure == nil, state != .completed else { return false }
    guard let nextAttemptAt else { return true }
    return nextAttemptAt <= now
  }

  /// 失敗を記録して次の試行時刻を決める（spec 9.2 の指数バックオフ）。
  mutating func recordFailure(at now: Date, parameters: UploadBackoff = UploadBackoff()) {
    attempt += 1
    state = .pending
    nextAttemptAt = now.addingTimeInterval(parameters.delayS(attempt: attempt))
  }

  /// 成功を記録する。
  mutating func recordSuccess(at now: Date) {
    attempt = 0
    nextAttemptAt = nil
    state = .completed
    completedAt = now
  }
}

/// 送るファイル 1 つ分。
struct PlannedUpload: Equatable, Sendable, Codable {
  /// 端末内のファイル名（接頭辞なし）。
  var name: String
  /// 送信するときの名前（spec 7.2 の接頭辞つき）。
  var uploadName: String
  /// 送信の識別子。再送でも変えない。
  var uploadID: UUID
  /// 送信済みか。`duplicate` も送信済みとして扱う（spec 9.2）。
  var isSent = false
  /// ファイルの SHA-256（16 進）。一度計算したら使い回す。
  var sha256: String?
}

/// 再試行しても直らない失敗（spec 6.2、9.1）。
struct UploadFailure: Equatable, Sendable, Codable {
  /// サーバーの `error_code`。
  var code: String
  /// 利用者に見せる文面。
  var message: String

  /// 参加コードが無効だったとき。
  static let invalidCode = UploadFailure(
    code: "invalid_code", message: "参加コードが登録されていません。研究者にご確認ください。")
}

/// 再試行の間隔（spec 9.2）。
struct UploadBackoff: Equatable, Sendable {
  /// 初回の待ち時間 [s]。
  var initialS: TimeInterval = 30
  /// 上限の待ち時間 [s]。
  var maximumS: TimeInterval = 3600

  /// `attempt` 回目の失敗のあと待つ時間 [s]。
  func delayS(attempt: Int) -> TimeInterval {
    guard attempt > 1 else { return initialS }
    // 2 のべき乗は回数が増えると急に大きくなるので、上限で頭打ちにする。
    let scaled = initialS * pow(2, Double(attempt - 1))
    return min(scaled, maximumS)
  }
}

/// 画面に出す送信の進み具合（spec 6.13）。
struct UploadProgress: Equatable, Sendable {
  /// 送信状態。
  var state: UploadState
  /// 送信済みのファイル数。
  var sentCount: Int
  /// 送るファイルの総数。
  var totalCount: Int
  /// 止まっている理由。`nil` なら順調。
  var failureMessage: String?

  /// 記録から作る。
  init(record: UploadRecord) {
    state = record.state
    sentCount = record.sentCount
    totalCount = record.files.count
    failureMessage = record.failure?.message
  }

  /// 各項目を指定して作る。
  init(state: UploadState, sentCount: Int, totalCount: Int, failureMessage: String? = nil) {
    self.state = state
    self.sentCount = sentCount
    self.totalCount = totalCount
    self.failureMessage = failureMessage
  }
}
