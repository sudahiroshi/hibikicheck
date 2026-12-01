import Foundation

/// ファイルとして保存する `SessionStore`（spec 8.1）。
///
/// 配置：
/// ```
/// Application Support/Sessions/{session_id}/session.json   セッションの内容（spec 7.3）
///                                          /progress.json  進行中の画面（spec 8.2。完了すると消す）
///                                          /upload.json    送信の計画と途中経過（spec 9.2）
///                                          /*.wav           音声（送信の完了から7日で消す。spec 8.1）
/// ```
/// 概要の一覧は、各ディレクトリの `session.json` を読んで作る。索引ファイルを持たないので、
/// 途中で電源が切れても食い違いが起きない。
struct FileSessionStore: SessionStore {
  /// `Sessions` を置く親ディレクトリ。
  let rootDirectory: URL

  /// 既定の場所（Application Support）で作る。
  init(rootDirectory: URL? = nil) {
    if let rootDirectory {
      self.rootDirectory = rootDirectory
    } else {
      let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      self.rootDirectory = (base.first ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("Sessions", isDirectory: true)
    }
  }

  private var fileManager: FileManager { .default }

  func directory(for sessionID: UUID) throws -> URL {
    let url = rootDirectory.appendingPathComponent(sessionID.uuidString, isDirectory: true)
    if !fileManager.fileExists(atPath: url.path) {
      do {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
      } catch {
        throw SessionStoreError.directoryCreationFailed(path: url.path)
      }
    }
    return url
  }

  func save(_ session: Session, progress: SessionProgress?) async throws {
    // 練習モードのデータは保存しない（spec 6.14）。
    guard !session.practice else { return }
    let directory = try directory(for: session.sessionID)
    do {
      try SessionCoding.encode(session)
        .write(to: directory.appendingPathComponent(Self.sessionFileName), options: .atomic)
      let progressURL = directory.appendingPathComponent("progress.json")
      if let progress {
        try SessionCoding.makeEncoder().encode(progress).write(to: progressURL, options: .atomic)
      } else if fileManager.fileExists(atPath: progressURL.path) {
        try fileManager.removeItem(at: progressURL)
      }
    } catch let error as SessionStoreError {
      throw error
    } catch {
      throw SessionStoreError.ioFailed(reason: String(describing: error))
    }
  }

  func unfinished() async throws -> (session: Session, progress: SessionProgress)? {
    let candidates = try loadAll()
      .compactMap { entry -> (Session, SessionProgress)? in
        guard let progress = entry.progress else { return nil }
        return (entry.session, progress)
      }
    // 直近に保存したものを返す。
    return candidates.max { $0.1.updatedAt < $1.1.updatedAt }
      .map { (session: $0.0, progress: $0.1) }
  }

  func summaries() async throws -> [SessionSummary] {
    try loadAll()
      .map { SessionSummary(session: $0.session, uploadState: $0.uploadState) }
      .sorted { $0.measuredAt > $1.measuredAt }
  }

  func discard(sessionID: UUID) async throws {
    let url = rootDirectory.appendingPathComponent(sessionID.uuidString, isDirectory: true)
    guard fileManager.fileExists(atPath: url.path) else { return }
    do {
      try fileManager.removeItem(at: url)
    } catch {
      throw SessionStoreError.ioFailed(reason: String(describing: error))
    }
  }

  func sessionData(for sessionID: UUID) throws -> Data {
    let url =
      rootDirectory
      .appendingPathComponent(sessionID.uuidString, isDirectory: true)
      .appendingPathComponent(Self.sessionFileName)
    guard let data = try? Data(contentsOf: url) else {
      throw SessionStoreError.notFound(sessionID: sessionID)
    }
    return data
  }

  func uploadRecord(for sessionID: UUID) async throws -> UploadRecord? {
    let url =
      rootDirectory
      .appendingPathComponent(sessionID.uuidString, isDirectory: true)
      .appendingPathComponent(Self.uploadFileName)
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? SessionCoding.makeDecoder().decode(UploadRecord.self, from: data)
  }

  func saveUploadRecord(_ record: UploadRecord, for sessionID: UUID) async throws {
    let url = try directory(for: sessionID).appendingPathComponent(Self.uploadFileName)
    do {
      try SessionCoding.makeEncoder().encode(record).write(to: url, options: .atomic)
    } catch {
      throw SessionStoreError.ioFailed(reason: String(describing: error))
    }
  }

  func pendingUploads() async throws -> [Session] {
    try loadAll()
      // 送信の計画（upload.json）があるものだけが対象。計画は測定を終えてから作るので、
      // 測定の途中のセッションは入らない。画面の進行（progress.json）では判定しない。
      // アップロード画面は測定フローの一部で、そこを開いている間も progress.json が残るため。
      .filter { entry in
        guard let state = entry.record?.state else { return false }
        return state != .completed
      }
      .map(\.session)
      .sorted { $0.createdAt < $1.createdAt }
  }

  func deleteAudioFiles(completedBefore date: Date) async throws {
    for entry in try loadAll() {
      // 送信が完了した時刻を起点にする（spec 8.1）。録音日時ではない。
      guard let completedAt = entry.record?.completedAt, completedAt < date else { continue }
      let directory =
        rootDirectory
        .appendingPathComponent(entry.session.sessionID.uuidString, isDirectory: true)
      guard
        let files = try? fileManager.contentsOfDirectory(
          at: directory, includingPropertiesForKeys: nil)
      else { continue }
      for file in files where file.pathExtension.lowercased() == "wav" {
        try? fileManager.removeItem(at: file)
      }
    }
  }

  // MARK: - 読み込み

  /// セッションの内容（spec 7.3）。
  static let sessionFileName = "session.json"
  /// 送信の計画と途中経過（spec 9.2）。
  static let uploadFileName = "upload.json"

  private struct Entry {
    let session: Session
    let progress: SessionProgress?
    let record: UploadRecord?

    /// 画面に出す送信状態（spec 6.13）。記録が無ければ未送信。
    var uploadState: UploadState { record?.state ?? .pending }
  }

  /// 保存されているセッションをすべて読む。読めないものは飛ばす。
  private func loadAll() throws -> [Entry] {
    guard fileManager.fileExists(atPath: rootDirectory.path) else { return [] }
    let directories =
      (try? fileManager.contentsOfDirectory(
        at: rootDirectory, includingPropertiesForKeys: nil)) ?? []
    let decoder = SessionCoding.makeDecoder()
    return directories.compactMap { directory in
      guard
        let data = try? Data(contentsOf: directory.appendingPathComponent(Self.sessionFileName)),
        let session = try? SessionCoding.decode(data)
      else { return nil }
      let progress = (try? Data(contentsOf: directory.appendingPathComponent("progress.json")))
        .flatMap { try? decoder.decode(SessionProgress.self, from: $0) }
      let record =
        (try? Data(contentsOf: directory.appendingPathComponent(Self.uploadFileName)))
        .flatMap { try? decoder.decode(UploadRecord.self, from: $0) }
      return Entry(session: session, progress: progress, record: record)
    }
  }
}
