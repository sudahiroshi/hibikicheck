import Foundation
import Observation
import os

/// 削除依頼のまとめ役（spec 11、16.1）。
///
/// 依頼は**先に端末へ保存してから**送る。オフラインでも受け付けられるようにするため。
/// 送れなかったものは、起動時と画面を開いたときに送り直す。
@MainActor
@Observable
final class DeletionCenter {
  /// この端末から出した依頼。新しいものが先。
  private(set) var records: [DeletionRecord] = []
  /// 送信または状態の問い合わせを行っている間は true。
  private(set) var isWorking = false

  private let store: any DeletionRequestStoring
  private let client: any UploadClient
  private let logger: Logger

  /// 依存を指定して作る。
  init(
    store: any DeletionRequestStoring,
    client: any UploadClient,
    logger: Logger = Logger(subsystem: "ReverbMeter", category: "deletion")
  ) {
    self.store = store
    self.client = client
    self.logger = logger
  }

  /// 保存してある依頼を読み、未送信のものを送る。
  func start() async {
    records = await store.load()
    await flushPending()
  }

  /// 依頼を受け付ける（spec 11）。
  ///
  /// 保存してから送るので、送信に失敗しても依頼は消えない。
  ///
  /// - Returns: 保存した依頼。
  @discardableResult
  func submit(
    code: String, scope: DeletionRequest.Scope, sessionIDs: [UUID], reason: String?
  ) async -> DeletionRecord {
    let record = DeletionRecord(
      code: code, scope: scope, sessionIDs: sessionIDs, reason: reason)
    try? await store.save(record)
    records = await store.load()
    await send(record)
    return record
  }

  /// 未送信の依頼を送る。
  func flushPending() async {
    let pending = records.filter(\.isPending)
    guard !pending.isEmpty else { return }
    isWorking = true
    defer { isWorking = false }
    for record in pending {
      await send(record)
    }
  }

  /// 依頼の状態を問い合わせて表示に反映する（spec 11）。
  ///
  /// 参加コードごとにまとめて問い合わせる。
  func refreshStatuses() async {
    let sent = records.filter { $0.receivedAt != nil }
    guard !sent.isEmpty else { return }
    isWorking = true
    defer { isWorking = false }

    var updated = records
    for (code, group) in Dictionary(grouping: sent, by: \.code) {
      do {
        let statuses = try await client.deletionStatus(
          code: code, requestIDs: group.map(\.requestID))
        for (requestID, state) in statuses {
          guard let index = updated.firstIndex(where: { $0.requestID == requestID }) else {
            continue
          }
          updated[index].state = state
        }
      } catch {
        // 通信できないだけなら、前回確かめた状態をそのまま出す。
        logger.notice("削除依頼の状態を確かめられませんでした: \(String(describing: error), privacy: .public)")
      }
    }
    try? await store.replaceAll(updated)
    records = await store.load()
  }

  /// このセッションにかかっている依頼（spec 6.14 の履歴の表示に使う）。
  func record(forSession sessionID: UUID, participationCode: String) -> DeletionRecord? {
    records.first { $0.covers(sessionID: sessionID, participationCode: participationCode) }
  }

  // MARK: - 送信

  private func send(_ record: DeletionRecord) async {
    var updated = record
    do {
      updated.receivedAt = try await client.requestDeletion(record.request)
      updated.state = .received
      updated.failure = nil
    } catch UploadError.invalidCode {
      // 何度送っても直らない。画面で知らせて再試行を止める（spec 6.2）。
      updated.failure = .invalidCode
    } catch {
      // 通信できないだけ。次の機会に送り直す。
      logger.notice("削除依頼を送れませんでした: \(String(describing: error), privacy: .public)")
      return
    }
    try? await store.save(updated)
    records = await store.load()
  }
}
