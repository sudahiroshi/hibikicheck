import Foundation

/// 施設の情報（spec 6.3、7.3 の `facility`）。
struct Facility: Equatable, Sendable, Codable {
  /// 都道府県。
  var prefecture: String
  /// 市町村。
  var city: String
  /// 施設名。
  var name: String

  /// 各項目を指定して作る。
  init(prefecture: String = "", city: String = "", name: String = "") {
    self.prefecture = prefecture
    self.city = city
    self.name = name
  }

  /// 次の画面へ進める状態か。
  var isComplete: Bool {
    !prefecture.isEmpty && !city.trimmed.isEmpty && !name.trimmed.isEmpty
  }
}

extension String {
  /// 前後の空白を取り除いた文字列。
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// 47 都道府県（spec 6.3）。
enum Prefectures {
  /// 北から南の順。
  static let all: [String] = [
    "北海道", "青森県", "岩手県", "宮城県", "秋田県", "山形県", "福島県",
    "茨城県", "栃木県", "群馬県", "埼玉県", "千葉県", "東京都", "神奈川県",
    "新潟県", "富山県", "石川県", "福井県", "山梨県", "長野県",
    "岐阜県", "静岡県", "愛知県", "三重県",
    "滋賀県", "京都府", "大阪府", "兵庫県", "奈良県", "和歌山県",
    "鳥取県", "島根県", "岡山県", "広島県", "山口県",
    "徳島県", "香川県", "愛媛県", "高知県",
    "福岡県", "佐賀県", "長崎県", "熊本県", "大分県", "宮崎県", "鹿児島県", "沖縄県",
  ]
}
