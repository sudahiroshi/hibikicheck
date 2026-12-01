import CryptoKit
import Foundation
import os

/// セッション単位の送信キュー（spec 9.2）。
///
/// 送信順は **WAV を 1 つずつ → 最後に `session.json`**。失敗は指数バックオフで再試行し、
/// サーバーが `duplicate` を返したら成功として扱う。途中経過は `upload.json` に残すので、
/// アプリが終了しても続きから送れる。
actor UploadQueue {
  /// 進み具合の知らせ（spec 6.13）。
  struct Event: Sendable {
    /// どのセッションの話か。
    var sessionID: UUID
    /// いまの進み具合。
    var progress: UploadProgress
  }

  /// 画面へ送る進み具合。
  nonisolated let events: AsyncStream<Event>

  private let store: any SessionStore
  private let client: any UploadClient
  private let backoff: UploadBackoff
  private let now: @Sendable () -> Date
  private let logger: Logger
  private let continuation: AsyncStream<Event>.Continuation
  private var worker: Task<Void, Never>?
  /// 1 回ぶんの処理が走っている間は true。
  ///
  /// actor は `await` のたびに別の呼び出しを受け入れるので、これが無いと
  /// `start()` の worker とそれ以外の呼び出しが同じファイルを二重に送りうる。
  private var isRunning = false

  /// 依存を指定して作る。
  ///
  /// - Parameter now: 現在時刻。テストでは固定した時計を渡す。
  init(
    store: any SessionStore,
    client: any UploadClient,
    backoff: UploadBackoff = UploadBackoff(),
    now: @escaping @Sendable () -> Date = { Date() },
    logger: Logger = Logger(subsystem: "ReverbMeter", category: "upload")
  ) {
    self.store = store
    self.client = client
    self.backoff = backoff
    self.now = now
    self.logger = logger
    (events, continuation) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingNewest(32))
  }

  deinit { continuation.finish() }

  // MARK: - 開始と停止

  /// 送信を始める（または、やり直す）。
  ///
  /// すでに動いていれば止めてから始める。新しいセッションが加わったときに、
  /// 長い待ち時間の途中でも拾えるようにするため。
  func start() {
    worker?.cancel()
    worker = Task { [weak self] in await self?.loop() }
  }

  /// 送信を止める。次に `start()` を呼ぶまで何もしない。
  func stop() {
    worker?.cancel()
    worker = nil
  }

  /// 測定を終えたセッションを送信待ちにする（spec 6.13）。
  ///
  /// 入れるだけで、送信は始めない。続けて `start()` を呼ぶこと
  /// （`UploadCenter` がそうしている）。
  ///
  /// - Parameter fileNames: 送る音声ファイルの名前（`session.json` は含めない）。
  func enqueue(_ session: Session, fileNames: [String]) async {
    guard !session.practice else { return }
    if (try? await store.uploadRecord(for: session.sessionID)) != nil { return }
    let record = UploadRecord(
      fileNames: fileNames.sorted(),
      participationCode: session.participationCode,
      sessionID: session.sessionID)
    await save(record, for: session.sessionID)
  }

  /// いま分かっている進み具合。
  func progress(for sessionID: UUID) async -> UploadProgress? {
    guard let record = try? await store.uploadRecord(for: sessionID) else { return nil }
    return UploadProgress(record: record)
  }

  // MARK: - 送信

  private func loop() async {
    while !Task.isCancelled {
      let wait = await runOnce()
      guard let wait else { return }
      try? await Task.sleep(for: .seconds(wait))
    }
  }

  /// 送れるものをすべて送る。次に待つ秒数を返す。送るものが無ければ `nil`。
  ///
  /// 待ち時間を挟まない 1 回ぶんの処理。テストからも呼ぶ。
  func runOnce() async -> TimeInterval? {
    guard !isRunning else { return nil }
    isRunning = true
    defer { isRunning = false }
    guard let sessions = try? await store.pendingUploads(), !sessions.isEmpty else { return nil }
    var earliest: Date?
    for session in sessions {
      if Task.isCancelled { return nil }
      guard var record = try? await store.uploadRecord(for: session.sessionID) else { continue }
      guard record.isReady(at: now()) else {
        if let next = record.nextAttemptAt, record.failure == nil {
          earliest = min(earliest ?? next, next)
        }
        continue
      }
      await send(session: session, record: &record)
      if let next = record.nextAttemptAt {
        earliest = min(earliest ?? next, next)
      }
    }
    guard let earliest else { return nil }
    // 時刻が過ぎていても、すぐに回し続けないよう最低 1 秒は空ける。
    return max(earliest.timeIntervalSince(now()), 1)
  }

  /// セッション 1 件を送る。
  private func send(session: Session, record: inout UploadRecord) async {
    record.state = .uploading
    await save(record, for: session.sessionID)

    for planned in record.remaining {
      if Task.isCancelled { return }
      guard let index = record.files.firstIndex(where: { $0.uploadID == planned.uploadID })
      else { continue }
      do {
        try await sendFile(at: index, session: session, record: &record)
      } catch let error as UploadError {
        handle(error, session: session, record: &record)
        await save(record, for: session.sessionID)
        return
      } catch {
        record.recordFailure(at: now(), parameters: backoff)
        await save(record, for: session.sessionID)
        return
      }
    }

    await finish(session: session, record: &record)
  }

  /// ファイルを 1 つ送る。
  private func sendFile(at index: Int, session: Session, record: inout UploadRecord) async throws {
    let directory = try store.directory(for: session.sessionID)
    let url = directory.appendingPathComponent(record.files[index].name)
    // ハッシュは一度計算したら使い回す。再送のたびに読み直すと時間がかかるため。
    let digest = try record.files[index].sha256 ?? Self.sha256Hex(of: url)
    record.files[index].sha256 = digest

    let outcome = try await client.uploadFile(
      FileUploadRequest(
        code: session.participationCode,
        sessionID: session.sessionID,
        roomID: session.room.roomID,
        roomName: session.room.name,
        uploadID: record.files[index].uploadID,
        fileName: record.files[index].uploadName,
        fileURL: url,
        sha256: digest,
        contentType: "audio/wav"))
    switch outcome {
    case .accepted, .duplicate:
      record.files[index].isSent = true
      record.attempt = 0
      await save(record, for: session.sessionID)
    }
  }

  /// すべてのファイルを送り終えたので `session.json` を送る（spec 9.2）。
  private func finish(session: Session, record: inout UploadRecord) async {
    do {
      let metadata = try store.sessionData(for: session.sessionID)
      let outcome = try await client.uploadSession(
        code: session.participationCode,
        sessionID: session.sessionID,
        uploadID: record.sessionUploadID,
        fileNames: record.uploadNames,
        metadata: metadata)
      if outcome.isComplete {
        record.recordSuccess(at: now())
      } else {
        // サーバーに届いていないファイルがある。送信済みの印を外してやり直す。
        // `upload_id` は変えないので、実際に届いていたものは `duplicate` で済む。
        logger.notice("受信できていないファイルがあるため送り直します")
        for index in record.files.indices { record.files[index].isSent = false }
        record.recordFailure(at: now(), parameters: backoff)
      }
    } catch let error as UploadError {
      handle(error, session: session, record: &record)
    } catch {
      record.recordFailure(at: now(), parameters: backoff)
    }
    await save(record, for: session.sessionID)
  }

  /// 失敗の種類ごとの扱いを決める。
  private func handle(_ error: UploadError, session: Session, record: inout UploadRecord) {
    switch error {
    case .invalidCode:
      // 何度送っても直らない。自動の再試行を止め、画面で知らせる（spec 6.2）。
      record.failure = .invalidCode
      record.state = .pending
      record.nextAttemptAt = nil
    case .apiURLNotConfigured:
      // 送信先がまだ決まっていない。設定が入るまで待つので、記録だけ残す。
      record.state = .pending
      record.recordFailure(at: now(), parameters: backoff)
    case .checksumMismatch:
      // ファイルが変わった可能性がある。ハッシュを計算し直して次の機会に送る。
      for index in record.files.indices where !record.files[index].isSent {
        record.files[index].sha256 = nil
      }
      record.recordFailure(at: now(), parameters: backoff)
    case .transport:
      record.recordFailure(at: now(), parameters: backoff)
    case .server(let code, let message):
      logger.error("送信できません: \(code, privacy: .public) \(message, privacy: .public)")
      record.recordFailure(at: now(), parameters: backoff)
    }
  }

  private func save(_ record: UploadRecord, for sessionID: UUID) async {
    try? await store.saveUploadRecord(record, for: sessionID)
    continuation.yield(Event(sessionID: sessionID, progress: UploadProgress(record: record)))
  }

  /// ファイルの SHA-256 を 16 進の小文字で返す（spec 9.2）。
  ///
  /// 数 MB を一度に読むので、録音が長くなった場合は分割読みに変える余地がある。
  static func sha256Hex(of url: URL) throws -> String {
    let data: Data
    do {
      data = try Data(contentsOf: url, options: .mappedIfSafe)
    } catch {
      throw UploadError.transport(reason: "ファイルを読めません: \(error)")
    }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
