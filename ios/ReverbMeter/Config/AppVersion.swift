import Foundation

/// `1.2.3` の形のバージョン（spec 9.1 の `min_app_version`）。
///
/// 文字列の大小比較では `10` が `9` より小さくなってしまうため、数値の組として比べる。
struct AppVersion: Equatable, Comparable, Sendable {
  /// メジャー・マイナー・パッチ。足りない部分は 0 として扱う。
  let components: [Int]

  /// `1.2.3` の形の文字列から作る。数字でない部分は 0 として扱う。
  init(_ text: String) {
    // `1.2.3-beta.1` のような接尾辞は比較に使わない（研究用の配布では使わないため）。
    let core = text.split(separator: "-", maxSplits: 1).first.map(String.init) ?? text
    let parsed = core.split(separator: ".").map { Int($0) ?? 0 }
    components = parsed.isEmpty ? [0] : parsed
  }

  static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
    let count = max(lhs.components.count, rhs.components.count)
    for index in 0..<count {
      let left = index < lhs.components.count ? lhs.components[index] : 0
      let right = index < rhs.components.count ? rhs.components[index] : 0
      if left != right { return left < right }
    }
    return false
  }
}

extension AppConfig {
  /// このアプリのバージョンが `min_app_version` を下回るか（spec 9.1）。
  ///
  /// 下回る場合はアップデートを促す。測定自体は続けられる（todo.md 段階 8）。
  func requiresUpdate(appVersion: String) -> Bool {
    AppVersion(appVersion) < AppVersion(minAppVersion)
  }
}
