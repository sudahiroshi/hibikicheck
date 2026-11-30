import Foundation

/// 設定の取得元（spec 9.1、16.1）。
///
/// 実装を差し替えることで、同梱の既定値だけを使う場合と、`CONFIG_URL` から取得する場合
/// （段階 8）を切り替えられる。
protocol ConfigProvider: Sendable {
  /// いま有効な設定。
  func current() async -> AppConfig

  /// 設定を取り直す。取得できない場合は前回値（または同梱の既定値）をそのまま返し、失敗しない。
  @discardableResult
  func refresh() async -> AppConfig
}

/// 設定 JSON の読み込みで起きる失敗。
enum ConfigLoadError: Error, Equatable {
  /// 同梱の設定ファイルが見つからない。
  case resourceMissing(name: String)
  /// JSON として読めない、または必須の項目が足りない。
  case decodingFailed(reason: String)
}

/// 設定 JSON を読み込む処理。
enum ConfigLoader {
  /// 同梱の設定ファイルの名前（拡張子を除く）。
  static let bundledResourceName = "default-config"

  /// バンドル内の既定設定を読み込む。
  static func loadBundled(from bundle: Bundle) throws -> AppConfig {
    guard let url = bundle.url(forResource: bundledResourceName, withExtension: "json") else {
      throw ConfigLoadError.resourceMissing(name: "\(bundledResourceName).json")
    }
    return try decode(try Data(contentsOf: url))
  }

  /// JSON データから設定を作る。`CONFIG_URL` から取得した内容にも使う（段階 8）。
  static func decode(_ data: Data) throws -> AppConfig {
    do {
      return try JSONDecoder().decode(AppConfig.self, from: data)
    } catch {
      throw ConfigLoadError.decodingFailed(reason: String(describing: error))
    }
  }
}
