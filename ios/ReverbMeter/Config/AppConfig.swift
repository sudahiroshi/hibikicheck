import AcousticsCore
import Foundation

/// 起動時に取得する設定（spec 9.1）。
///
/// 取得できない場合は前回取得分、それも無ければアプリ同梱の既定値を使う。
struct AppConfig: Equatable, Sendable {
  /// 設定の版。`session.json` の `config_version` に記録する（spec 7.3）。
  var configVersion: String
  /// 送信先（spec 9.3）。未設定の間は送信を行わない。
  var apiURL: URL?
  /// これより古いアプリはアップデートを促す。
  var minAppVersion: String
  /// プライバシーポリシーの掲載先（todo.md 段階 9）。
  var privacyPolicyURL: URL?
  /// 問い合わせ先（todo.md 段階 9）。
  var contact: String?
  /// 測定・解析のパラメータ。
  var params: ConfigParameters
  /// 画面に出す文面（spec 6.1）。指定した項目だけが差し替わる。
  var texts: TextCatalog

  init(
    configVersion: String,
    apiURL: URL? = nil,
    minAppVersion: String = "0.0.0",
    privacyPolicyURL: URL? = nil,
    contact: String? = nil,
    params: ConfigParameters = ConfigParameters(),
    texts: TextCatalog = TextCatalog.default
  ) {
    self.configVersion = configVersion
    self.apiURL = apiURL
    self.minAppVersion = minAppVersion
    self.privacyPolicyURL = privacyPolicyURL
    self.contact = contact
    self.params = params
    self.texts = texts
  }
}

extension AppConfig: Codable {
  private enum CodingKeys: String, CodingKey {
    case configVersion = "config_version"
    case apiURL = "api_url"
    case minAppVersion = "min_app_version"
    case privacyPolicyURL = "privacy_policy_url"
    case contact
    case params
    case texts
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      configVersion: try container.decode(String.self, forKey: .configVersion),
      apiURL: try container.optionalURL(.apiURL),
      minAppVersion: try container.decodeIfPresent(String.self, forKey: .minAppVersion) ?? "0.0.0",
      privacyPolicyURL: try container.optionalURL(.privacyPolicyURL),
      contact: try container.decodeIfPresent(String.self, forKey: .contact),
      params: try container.decodeIfPresent(ConfigParameters.self, forKey: .params)
        ?? ConfigParameters(),
      texts: try container.decodeIfPresent(TextCatalog.self, forKey: .texts)
        ?? TextCatalog.default
    )
  }
}

extension KeyedDecodingContainer {
  /// 空文字と欠落をどちらも「未設定」として扱う。
  ///
  /// 設定 JSON では未決の項目を空文字で置いている場合がある（todo.md 段階 0、9）。
  fileprivate func optionalURL(_ key: Key) throws -> URL? {
    guard let text = try decodeIfPresent(String.self, forKey: key), !text.isEmpty else {
      return nil
    }
    return URL(string: text)
  }
}
