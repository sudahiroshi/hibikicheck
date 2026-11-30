import Foundation

/// 部屋の用途（spec 6.4）。
///
/// `session.json` には spec 7.3 の例にならって日本語の文字列で記録する。
enum RoomUsage: String, CaseIterable, Codable, Sendable {
  case nurseryRoom = "保育室"
  case multipurposeRoom = "多目的室"
  case infantRoom = "乳児室"
  case crawlingRoom = "ほふく室"
  case other = "その他"

  /// 画面に出す名前。
  var label: String { rawValue }
  /// 自由記述を添えるか。
  var needsFreeText: Bool { self == .other }
}

/// 部屋の形（spec 6.4）。
enum RoomShape: String, CaseIterable, Codable, Sendable {
  /// 長方形。
  case rectangle
  /// 凹凸（長方形から角を切り欠いた形）。
  case notched

  var label: String {
    switch self {
    case .rectangle: "長方形"
    case .notched: "凹凸"
    }
  }
}

/// 切り欠きの位置（spec 6.4）。入口に立って部屋を見た向きで表す（spec 4.4.1）。
enum NotchCorner: String, CaseIterable, Codable, Sendable {
  case leftBack = "left_back"
  case rightBack = "right_back"
  case leftFront = "left_front"
  case rightFront = "right_front"

  var label: String {
    switch self {
    case .leftBack: "左奥"
    case .rightBack: "右奥"
    case .leftFront: "左手前"
    case .rightFront: "右手前"
    }
  }
}

/// 天井の形（spec 6.4）。
enum CeilingType: String, CaseIterable, Codable, Sendable {
  case flat
  case sloped

  var label: String {
    switch self {
    case .flat: "平ら"
    case .sloped: "傾斜"
    }
  }
}

/// 床の仕上げ（spec 6.4）。
enum FloorFinish: String, CaseIterable, Codable, Sendable {
  case flooring = "フローリング"
  case cushionFloor = "クッションフロア"
  case tatami = "畳"
  case carpet = "カーペット"
  case other = "その他"

  var label: String { rawValue }
}

/// 天井の仕上げ（spec 6.4）。
enum CeilingFinish: String, CaseIterable, Codable, Sendable {
  case acousticBoard = "吸音板"
  case plasterboard = "石こうボード・板張り"
  case other = "その他"
  case unknown = "わからない"

  var label: String {
    switch self {
    case .acousticBoard: "吸音板（小さな穴や模様のある板）"
    default: rawValue
    }
  }
}

/// 窓の面積（spec 6.4）。
enum WindowArea: String, CaseIterable, Codable, Sendable {
  case small = "少ない"
  case medium = "普通"
  case large = "多い"

  var label: String {
    self == .large ? "多い（壁一面など）" : rawValue
  }
}

/// 可動式の間仕切り（spec 6.4）。
enum Partition: String, CaseIterable, Codable, Sendable {
  case none = "ない"
  case closed = "閉めた"
  case open = "開いている"

  var label: String { rawValue }
}

/// 残っている大きな物（spec 6.4。複数選択）。
enum RemainingObject: String, CaseIterable, Codable, Sendable {
  case mattress = "マット・布団"
  case shelf = "ロッカー・棚"
  case piano = "ピアノ"
  case other = "その他"
  case none = "なし"

  var label: String { rawValue }
  /// 「なし」はほかの選択と同時に選べない。
  var isExclusive: Bool { self == .none }
}
