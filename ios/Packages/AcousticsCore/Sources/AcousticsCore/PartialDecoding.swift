import Foundation

extension KeyedDecodingContainer {
  /// キーが無い場合に既定値を返す。
  ///
  /// 設定 JSON は変更したい項目だけを含む（spec 9.1 の例）ため、
  /// パラメータの復号では未指定の項目を既定値のまま残す。
  func value<T: Decodable>(_ key: Key, _ fallback: T) throws -> T {
    try decodeIfPresent(T.self, forKey: key) ?? fallback
  }
}
