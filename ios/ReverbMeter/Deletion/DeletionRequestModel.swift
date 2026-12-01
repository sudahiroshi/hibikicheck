import Foundation
import Observation

/// 削除依頼の画面の状態と操作（spec 11、16.1）。
@MainActor
@Observable
final class DeletionRequestModel {
  /// 依頼の範囲。
  enum Target: String, CaseIterable, Identifiable, Sendable {
    /// 選んだセッションだけ。
    case sessions
    /// その参加コードのすべてのデータ。
    case facility

    var id: String { rawValue }

    var title: String {
      switch self {
      case .sessions: "選んだ測定"
      case .facility: "この施設のすべて"
      }
    }
  }

  /// 選べる対象（送信済みのセッションだけ、spec 11）。
  private(set) var sentSessions: [SessionSummary] = []
  /// まだ送っていないセッション。端末から消すだけで済む。
  private(set) var unsentSessions: [SessionSummary] = []
  /// 依頼の範囲。
  var target: Target = .sessions
  /// 選んだセッション。
  var selected: Set<UUID> = []
  /// 理由（任意）。
  var reason = ""
  /// 施設全体の依頼のときに選ぶ参加コード。
  var facilityCode = ""
  /// 誤操作を防ぐための参加コードの再入力。
  var confirmationCode = ""
  /// 送信中か。
  private(set) var isSubmitting = false
  /// 送信し終えたか。
  private(set) var hasSubmitted = false

  private let store: any SessionStore
  private let center: DeletionCenter

  /// 依存を指定して作る。
  init(store: any SessionStore, center: DeletionCenter) {
    self.store = store
    self.center = center
  }

  /// 一覧を読み直す。
  func load() async {
    let summaries = (try? await store.summaries()) ?? []
    let real = summaries.filter { !$0.isPractice }
    sentSessions = real.filter { $0.uploadState == .completed }
    unsentSessions = real.filter { $0.uploadState != .completed }
    selected = selected.intersection(sentSessions.map(\.sessionID))
    if facilityCode.isEmpty { facilityCode = availableCodes.first ?? "" }
    await center.refreshStatuses()
  }

  /// 履歴にある参加コード（新しい順）。
  var availableCodes: [String] {
    var seen: [String] = []
    for summary in sentSessions where !summary.participationCode.isEmpty {
      if !seen.contains(summary.participationCode) { seen.append(summary.participationCode) }
    }
    return seen
  }

  /// 送信できる状態か。
  var canSubmit: Bool {
    guard !isSubmitting else { return false }
    switch target {
    case .sessions:
      return !selected.isEmpty
    case .facility:
      // 押し間違いの影響が大きいので、参加コードの再入力を求める（todo.md 段階 9）。
      guard !facilityCode.isEmpty else { return false }
      return confirmationCode.trimmed.uppercased() == facilityCode.uppercased()
    }
  }

  /// 確認画面に出す説明。
  var confirmationText: String {
    switch target {
    case .sessions:
      "選んだ \(selected.count) 件の測定データについて、削除を依頼します。"
    case .facility:
      "参加コード \(facilityCode) で送ったすべてのデータについて、削除を依頼します。"
        + "\nほかの端末で測ったものも対象になります。"
    }
  }

  /// 選んだセッションの選択を切り替える。
  func toggle(_ sessionID: UUID) {
    if selected.contains(sessionID) {
      selected.remove(sessionID)
    } else {
      selected.insert(sessionID)
    }
  }

  /// 依頼を送る（spec 11）。
  ///
  /// 選んだセッションの参加コードが複数にまたがる場合は、コードごとに 1 件ずつ出す。
  /// サーバーはコードごとに照合するため（spec 10.3）。
  func submit() async {
    guard canSubmit else { return }
    isSubmitting = true
    defer {
      isSubmitting = false
      hasSubmitted = true
    }

    let trimmedReason = reason.trimmed.isEmpty ? nil : reason.trimmed
    switch target {
    case .facility:
      await center.submit(
        code: facilityCode, scope: .facility, sessionIDs: [], reason: trimmedReason)
    case .sessions:
      let chosen = sentSessions.filter { selected.contains($0.sessionID) }
      for (code, group) in Dictionary(grouping: chosen, by: \.participationCode) {
        await center.submit(
          code: code, scope: .session, sessionIDs: group.map(\.sessionID),
          reason: trimmedReason)
      }
    }
  }

  /// まだ送っていないセッションを端末から消す。
  ///
  /// サーバーには届いていないので、削除依頼は要らない。
  func discardLocally(_ sessionID: UUID) async {
    try? await store.discard(sessionID: sessionID)
    await load()
  }

  /// このセッションにかかっている依頼（あれば）。
  func deletionRecord(for summary: SessionSummary) -> DeletionRecord? {
    center.record(
      forSession: summary.sessionID, participationCode: summary.participationCode)
  }
}
