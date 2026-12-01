import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 設定の取得とフォールバック、音声の自動削除（spec 8.1、9.1）。
@Suite("設定の取得と音声の片付け")
struct ConfigAndRetentionTests {

  // MARK: - min_app_version（spec 9.1）

  @Test("バージョンは数値の組として比べる")
  func comparesVersionsNumerically() {
    #expect(AppVersion("1.9.0") < AppVersion("1.10.0"))
    #expect(AppVersion("1.2.3") < AppVersion("1.3"))
    #expect(!(AppVersion("2.0.0") < AppVersion("1.99.99")))
    #expect(!(AppVersion("1.0") < AppVersion("1.0.0")))
    #expect(AppVersion("1.0.0-beta.1") == AppVersion("1.0.0"))
  }

  @Test("min_app_version より古ければ更新を促す")
  func detectsOutdatedApp() {
    let config = AppConfig(configVersion: "t", minAppVersion: "1.2.0")
    #expect(config.requiresUpdate(appVersion: "1.1.9"))
    #expect(!config.requiresUpdate(appVersion: "1.2.0"))
    #expect(!config.requiresUpdate(appVersion: "1.3.0"))
  }

  // MARK: - 設定の取得（spec 9.1）

  /// 決めた中身を返す取得役。
  private struct StubFetcher: ConfigFetching {
    var data: Data?
    var error: (any Error)?

    func fetch() async throws -> Data? {
      if let error { throw error }
      return data
    }
  }

  private func makeCacheURL() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("config-\(UUID().uuidString).json")
  }

  @Test("取得できたらそれを使い、次の起動のために保存する")
  func usesFetchedConfig() async throws {
    let cacheURL = makeCacheURL()
    defer { try? FileManager.default.removeItem(at: cacheURL) }
    let json = Data(#"{"config_version":"2026-12-01.1","api_url":"https://example.org/exec"}"#.utf8)

    let provider = RemoteConfigProvider(
      url: URL(string: "https://example.org/config.json"),
      fetcher: StubFetcher(data: json), cacheURL: cacheURL)
    let config = await provider.refresh()

    #expect(config.configVersion == "2026-12-01.1")
    #expect(config.apiURL?.absoluteString == "https://example.org/exec")
    #expect(FileManager.default.fileExists(atPath: cacheURL.path))
  }

  @Test("取得できなければ前回取得分を使う")
  func fallsBackToCache() async throws {
    let cacheURL = makeCacheURL()
    defer { try? FileManager.default.removeItem(at: cacheURL) }
    try Data(#"{"config_version":"前回","api_url":"https://example.org/old"}"#.utf8)
      .write(to: cacheURL)

    let provider = RemoteConfigProvider(
      url: URL(string: "https://example.org/config.json"),
      fetcher: StubFetcher(error: URLError(.notConnectedToInternet)), cacheURL: cacheURL)
    let config = await provider.refresh()

    #expect(config.configVersion == "前回")
  }

  @Test("前回取得分も無ければ同梱の既定値を使う（失敗しない）")
  func fallsBackToBundled() async throws {
    let cacheURL = makeCacheURL()
    let provider = RemoteConfigProvider(
      url: nil, fetcher: StubFetcher(error: URLError(.notConnectedToInternet)),
      cacheURL: cacheURL, bundle: Bundle(for: BundleToken.self))
    let config = await provider.refresh()

    // 同梱の設定が読めない場合もコード上の既定値へ落ちるので、例外にはならない。
    #expect(!config.configVersion.isEmpty)
    #expect(config.params.audioRetentionDays == 7)
  }

  @Test("壊れた JSON を受け取っても前回値のまま進む")
  func ignoresBrokenResponse() async throws {
    let cacheURL = makeCacheURL()
    defer { try? FileManager.default.removeItem(at: cacheURL) }
    try Data(#"{"config_version":"前回"}"#.utf8).write(to: cacheURL)

    let provider = RemoteConfigProvider(
      url: URL(string: "https://example.org/config.json"),
      fetcher: StubFetcher(data: Data("壊れている".utf8)), cacheURL: cacheURL)
    let config = await provider.refresh()

    #expect(config.configVersion == "前回")
  }

  // MARK: - 音声の自動削除（spec 8.1）

  @Test("音声を消す起点は送信の完了時刻（録音日時ではない）")
  func deletesAudioBasedOnUploadCompletion() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("retention-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FileSessionStore(rootDirectory: directory)

    let session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, participationCode: "ABC123")
    try await store.save(session, progress: nil)
    let sessionDirectory = try store.directory(for: session.sessionID)
    let wav = sessionDirectory.appendingPathComponent("noise.wav")
    try Data([0, 1, 2]).write(to: wav)

    // きょう送信を終えたばかりのセッション。録音ファイル自体はいま作ったもの。
    var record = UploadRecord(
      fileNames: ["noise.wav"], participationCode: "ABC123", sessionID: session.sessionID)
    record.recordSuccess(at: Date())
    try await store.saveUploadRecord(record, for: session.sessionID)

    // 7 日前より古いものを消す指示を出しても、きょう送ったものは消えない。
    try await store.deleteAudioFiles(
      completedBefore: Date().addingTimeInterval(-7 * 24 * 60 * 60))
    #expect(FileManager.default.fileExists(atPath: wav.path))

    // 送信の完了が 8 日前なら消える。
    record.completedAt = Date().addingTimeInterval(-8 * 24 * 60 * 60)
    try await store.saveUploadRecord(record, for: session.sessionID)
    try await store.deleteAudioFiles(
      completedBefore: Date().addingTimeInterval(-7 * 24 * 60 * 60))
    #expect(!FileManager.default.fileExists(atPath: wav.path))
    // 概要は残す（spec 8.1）。
    let summaries = try await store.summaries()
    #expect(summaries.count == 1)
  }

  @Test("送信が終わっていないセッションの音声は消さない（spec 8.1）")
  func keepsAudioUntilUploaded() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("retention-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FileSessionStore(rootDirectory: directory)

    let session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, participationCode: "ABC123")
    try await store.save(session, progress: nil)
    let wav = try store.directory(for: session.sessionID).appendingPathComponent("noise.wav")
    try Data([0, 1, 2]).write(to: wav)

    try await store.deleteAudioFiles(completedBefore: Date())
    #expect(FileManager.default.fileExists(atPath: wav.path))
  }
}

/// テスト用のバンドルを指すための印。
private final class BundleToken {}
