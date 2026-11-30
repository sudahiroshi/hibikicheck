import AcousticsCore
import Foundation

/// 「椅子や机の上」に置いた物（spec 4.5）。
///
/// `session.json` には spec 7.3 の例にならって英語の識別子で記録し、画面には日本語を出す。
enum PlacementObject: String, CaseIterable, Sendable, Codable {
  case childDesk = "child_desk"
  case childChair = "child_chair"
  case adultDesk = "adult_desk"
  case adultChair = "adult_chair"
  case shelf
  case piano
  case other

  /// 画面に出す名前。
  var label: String {
    switch self {
    case .childDesk: "子ども用の机"
    case .childChair: "子ども用の椅子"
    case .adultDesk: "大人用の机"
    case .adultChair: "大人用の椅子"
    case .shelf: "棚"
    case .piano: "ピアノ"
    case .other: "その他"
    }
  }
}

extension MountingMethod {
  /// 画面に出す名前。
  var label: String {
    switch self {
    case .tripod: "三脚"
    case .furniture: "椅子や机の上"
    case .handheld: "手持ち"
    }
  }

  /// 優先順位（spec 4.5。小さいほど望ましい）。
  var priority: Int {
    switch self {
    case .tripod: 0
    case .furniture: 1
    case .handheld: 2
    }
  }
}

/// 設置方法ごとの案内（spec 4.5）。
enum MountingGuidance {
  /// 端末の向き（全方法共通）。
  static let orientation =
    "画面を上にして水平にし、本体の下端（マイク・スピーカー側）を奥の壁に向けてください。"

  /// 手持ちの場合の追加の案内。
  static let handheld =
    "奥の壁を向いて立ち、腕を前に伸ばして体から離し、胸の高さで持ってください。"

  /// 方法ごとの注意。
  static func note(for method: MountingMethod, role: PositionRole, parameters: MountingParameters)
    -> String
  {
    switch method {
    case .tripod:
      let height =
        role == .player
        ? parameters.tripodHeightPlayerM : parameters.tripodHeightRecorderM
      return String(format: "三脚の高さは %.1f m くらいが目安です。", height)
    case .furniture:
      return "できるだけ安定した物の上に置いてください。置いた物を記録します。"
    case .handheld:
      return handheld + " 測定中は動かないでください。"
    }
  }
}
