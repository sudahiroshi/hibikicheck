import Foundation

/// ビルド設定から決まる値をまとめて参照するための窓口。
///
/// `Bundle` や条件コンパイルの判定を各所に散らさず、ここだけに閉じ込める（spec 16.1）。
enum BuildEnvironment {
  /// 開発用の検証機能が有効か（spec 15.1）。
  ///
  /// `DEV_TOOLS` は Debug 構成と開発者向けの DevRelease 構成でのみ定義する。
  /// Release 構成では定義しないため、関連するコードはコンパイル対象から外れる。
  static var isDevToolsEnabled: Bool {
    #if DEV_TOOLS
      true
    #else
      false
    #endif
  }

  /// 起動時に設定 JSON を取得する URL（spec 9.1）。
  ///
  /// ビルド設定 `CONFIG_URL` を Info.plist 経由で渡す。未設定なら `nil` を返し、
  /// アプリ同梱の既定設定だけを使う。
  static var configURL: URL? {
    guard let value = infoPlistString("ConfigURL"), !value.isEmpty else { return nil }
    return URL(string: value)
  }

  /// アプリのバージョン（spec 7.3 の `app_version`）。
  static var appVersion: String {
    infoPlistString("CFBundleShortVersionString") ?? "0.0.0"
  }

  /// ビルド番号。
  static var buildNumber: String {
    infoPlistString("CFBundleVersion") ?? "0"
  }

  private static func infoPlistString(_ key: String) -> String? {
    Bundle.main.object(forInfoDictionaryKey: key) as? String
  }
}
