import Foundation
import Observation
import os

/// 画面から見た送信のまとめ役（spec 6.13、16.1）。
///
/// キュー（`UploadQueue`）は actor なので、画面が見るための状態をここで持つ。
@MainActor
@Observable
final class UploadCenter {
  /// セッションごとの進み具合。
  private(set) var progress: [UUID: UploadProgress] = [:]
  /// 参加コードの照合中か（spec 6.2）。
  private(set) var isVerifying = false

  private let store: any SessionStore
  private let queue: UploadQueue
  /// 応答をすぐ使うやり取り（参加コードの照合、削除依頼）に使う。
  private let foreground: any UploadClient
  private let logger: Logger
  private var observer: Task<Void, Never>?

  /// 依存を指定して作る。
  init(
    store: any SessionStore,
    queue: UploadQueue,
    foreground: any UploadClient,
    logger: Logger = Logger(subsystem: "ReverbMeter", category: "upload")
  ) {
    self.store = store
    self.queue = queue
    self.foreground = foreground
    self.logger = logger
  }

  /// 実機で使う組み合わせを作る（spec 9.2）。
  static func make(store: any SessionStore, apiURL: URL?) -> UploadCenter {
    let transport = BackgroundUploadTransport.shared
    transport.reconnect()
    return UploadCenter(
      store: store,
      queue: UploadQueue(
        store: store, client: HTTPUploadClient(apiURL: apiURL, transport: transport)),
      foreground: HTTPUploadClient(apiURL: apiURL))
  }

  /// 送信を始め、進み具合の受け取りを始める。
  func start() async {
    if observer == nil {
      observer = Task { [weak self] in
        guard let events = await self?.queue.events else { return }
        for await event in events {
          await self?.apply(event)
        }
      }
    }
    await loadProgress()
    await queue.start()
  }

  /// 送信を止める。
  func stop() async {
    observer?.cancel()
    observer = nil
    await queue.stop()
  }

  /// 測定を終えたセッションを送信待ちにする（spec 6.13）。
  func enqueue(_ session: Session, fileNames: [String]) async {
    await queue.enqueue(session, fileNames: fileNames)
    await queue.start()
    if let current = await queue.progress(for: session.sessionID) {
      progress[session.sessionID] = current
    }
  }

  /// 参加コードをサーバーで照合する（spec 6.2）。
  ///
  /// オフラインなど照合できない場合は `nil` を返す。呼び出し側は形式チェックだけで先へ進める。
  func verifyCode(_ code: String) async -> CodeVerification? {
    isVerifying = true
    defer { isVerifying = false }
    do {
      return try await foreground.verifyCode(code)
    } catch UploadError.apiURLNotConfigured {
      return nil
    } catch {
      logger.notice("参加コードを照合できませんでした: \(String(describing: error), privacy: .public)")
      return nil
    }
  }

  /// 送信が終わって日数が経った音声ファイルを消す（spec 8.1）。
  func cleanUpAudio(retentionDays: Int) async {
    let threshold = Date().addingTimeInterval(-Double(retentionDays) * 24 * 60 * 60)
    do {
      try await store.deleteAudioFiles(completedBefore: threshold)
    } catch {
      logger.notice("音声を片付けられませんでした: \(String(describing: error), privacy: .public)")
    }
  }

  private func apply(_ event: UploadQueue.Event) {
    progress[event.sessionID] = event.progress
  }

  /// 保存してある途中経過を読み込む（起動直後の表示用）。
  private func loadProgress() async {
    guard let sessions = try? await store.pendingUploads() else { return }
    for session in sessions {
      if let current = await queue.progress(for: session.sessionID) {
        progress[session.sessionID] = current
      }
    }
  }
}
