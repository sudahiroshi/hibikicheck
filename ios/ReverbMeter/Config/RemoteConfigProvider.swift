import Foundation
import os

/// 設定 JSON を取り、取れなければ前回値、それも無ければ同梱の既定値を使う（spec 9.1）。
///
/// 取得は失敗しうるが、**このクラスは失敗を投げない**。現場で通信が無くても測定を
/// 始められる必要があるため、常に何らかの設定を返す。
actor RemoteConfigProvider: ConfigProvider {
  /// 取得をまかせる相手。テストでは差し替える（spec 16.1）。
  private let fetcher: any ConfigFetching
  /// 前回取得分を置く場所。`nil` なら保存しない。
  private let cacheURL: URL?
  /// 同梱の既定値。取得も前回値も使えないときの最後の拠り所。
  private let bundled: AppConfig
  private let logger: Logger

  private var cached: AppConfig?

  /// 依存を指定して作る。
  ///
  /// - Parameters:
  ///   - url: 設定 JSON の取得先。`nil`（`CONFIG_URL` が空）なら取得しない。
  ///   - cacheURL: 前回取得分の置き場所。既定は Application Support の `config.json`。
  init(
    url: URL?,
    fetcher: (any ConfigFetching)? = nil,
    cacheURL: URL? = RemoteConfigProvider.defaultCacheURL(),
    bundle: Bundle = .main,
    logger: Logger = Logger(subsystem: "ReverbMeter", category: "config")
  ) {
    self.fetcher = fetcher ?? URLSessionConfigFetcher(url: url)
    self.cacheURL = cacheURL
    self.logger = logger
    do {
      bundled = try ConfigLoader.loadBundled(from: bundle)
    } catch {
      logger.error("同梱の設定を読み込めませんでした: \(String(describing: error), privacy: .public)")
      bundled = AppConfig(configVersion: "fallback")
    }
  }

  /// 既定のキャッシュ先（Application Support の `config.json`）。
  static func defaultCacheURL() -> URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("config.json")
  }

  func current() async -> AppConfig {
    if let cached { return cached }
    let config = loadCache() ?? bundled
    cached = config
    return config
  }

  @discardableResult
  func refresh() async -> AppConfig {
    if let fetched = await fetchLatest() {
      cached = fetched
      saveCache(fetched)
      return fetched
    }
    return await current()
  }

  /// 取得を試す。取れなければ `nil`（失敗は記録だけ残す）。
  private func fetchLatest() async -> AppConfig? {
    do {
      guard let data = try await fetcher.fetch() else { return nil }
      return try ConfigLoader.decode(data)
    } catch {
      logger.notice("設定を取得できませんでした: \(String(describing: error), privacy: .public)")
      return nil
    }
  }

  private func loadCache() -> AppConfig? {
    guard let cacheURL, let data = try? Data(contentsOf: cacheURL) else { return nil }
    return try? ConfigLoader.decode(data)
  }

  private func saveCache(_ config: AppConfig) {
    guard let cacheURL else { return }
    do {
      let data = try JSONEncoder().encode(config)
      try FileManager.default.createDirectory(
        at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: cacheURL, options: .atomic)
    } catch {
      logger.notice("設定を保存できませんでした: \(String(describing: error), privacy: .public)")
    }
  }
}

/// 設定 JSON を取ってくる処理（spec 16.1）。
protocol ConfigFetching: Sendable {
  /// 設定 JSON の中身。取得先が設定されていなければ `nil` を返す。
  func fetch() async throws -> Data?
}

/// `CONFIG_URL` から HTTPS で取る実装（spec 9.1）。
struct URLSessionConfigFetcher: ConfigFetching {
  /// 取得先。`nil` なら何もしない。
  let url: URL?
  /// 取得の上限時間 [s]。現場で待たされないよう短くする。
  var timeoutS: TimeInterval = 10

  func fetch() async throws -> Data? {
    guard let url else { return nil }
    var request = URLRequest(url: url)
    request.timeoutInterval = timeoutS
    // 端末のキャッシュではなく毎回取りに行く。設定の反映が遅れないようにするため。
    request.cachePolicy = .reloadIgnoringLocalCacheData
    let (data, response) = try await URLSession.shared.data(for: request)
    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
      throw ConfigLoadError.decodingFailed(reason: "HTTP \(http.statusCode)")
    }
    return data
  }
}
