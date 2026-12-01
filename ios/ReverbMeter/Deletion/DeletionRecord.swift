import Foundation

/// この端末から出した削除依頼（spec 11）。
///
/// オフラインでも依頼を受け付けられるよう、端末に残してから送る。
/// **`request_id` は一度決めたら変えない。**同じ `request_id` の再送はサーバーが
/// `duplicate` を返すので、二重に受け付けられない（spec 10.3）。
struct DeletionRecord: Equatable, Sendable, Codable, Identifiable {
  var id: UUID { requestID }

  /// 依頼の識別子。
  var requestID: UUID
  /// 参加コード。施設全体の依頼では、この施設のすべてのデータが対象になる。
  var code: String
  /// 対象の範囲。
  var scope: DeletionRequest.Scope
  /// `scope` が `session` のときの対象。
  var sessionIDs: [UUID]
  /// 理由（任意）。
  var reason: String?
  /// 依頼を作った時刻。
  var createdAt: Date
  /// サーバーが受け付けた時刻。未送信なら `nil`。
  var receivedAt: Date?
  /// 最後に確認した状態（spec 10.2）。問い合わせる前は `nil`。
  var state: DeletionState?
  /// 再試行しても直らない失敗（参加コードが無効など）。
  var failure: UploadFailure?

  /// 新しい依頼を作る。
  init(
    code: String,
    scope: DeletionRequest.Scope,
    sessionIDs: [UUID],
    reason: String?,
    requestID: UUID = UUID(),
    createdAt: Date = Date()
  ) {
    self.requestID = requestID
    self.code = code
    self.scope = scope
    self.sessionIDs = sessionIDs
    self.reason = reason?.isEmpty == true ? nil : reason
    self.createdAt = createdAt
  }

  /// まだサーバーへ届いていないか。
  var isPending: Bool { receivedAt == nil && failure == nil }

  /// 画面に出す状態の文面（spec 11）。
  var statusText: String {
    if let failure { return failure.message }
    guard receivedAt != nil else { return "送信待ち" }
    return switch state {
    case .handled: "対応済み"
    case .received, nil: "受付済み"
    }
  }

  /// このセッションがこの依頼の対象か。
  ///
  /// - Parameter participationCode: そのセッションの参加コード。施設全体の依頼の判定に使う。
  func covers(sessionID: UUID, participationCode: String) -> Bool {
    switch scope {
    case .session:
      sessionIDs.contains(sessionID)
    case .facility:
      participationCode == code
    }
  }

  /// `UploadClient` へ渡す形にする。
  var request: DeletionRequest {
    DeletionRequest(
      code: code, requestID: requestID, scope: scope, sessionIDs: sessionIDs, reason: reason)
  }
}
