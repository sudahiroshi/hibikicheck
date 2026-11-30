import Foundation
import os

/// アプリ同梱の既定設定だけを返す実装（spec 9.1）。
///
/// `CONFIG_URL` からの取得・キャッシュ・`min_app_version` の確認は段階 8 で
/// 別の `ConfigProvider` 実装として追加する。
struct BundledConfigProvider: ConfigProvider {
  private let config: AppConfig

  /// 同梱の設定を読み込む。読めない場合はコード上の既定値を使い、記録だけ残す。
  ///
  /// 同梱ファイルが壊れていてもアプリが起動しなくならないようにするため、ここでは失敗させない。
  init(
    bundle: Bundle = .main, logger: Logger = Logger(subsystem: "ReverbMeter", category: "config")
  ) {
    do {
      config = try ConfigLoader.loadBundled(from: bundle)
    } catch {
      logger.error("同梱の設定を読み込めませんでした: \(String(describing: error), privacy: .public)")
      config = AppConfig(configVersion: "fallback")
    }
  }

  func current() async -> AppConfig { config }

  @discardableResult
  func refresh() async -> AppConfig { config }
}
