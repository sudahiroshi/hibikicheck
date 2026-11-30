import Foundation

/// 測定の画面（spec 6.0 の 13 画面）。
enum FlowStep: Int, CaseIterable, Codable, Sendable {
  /// 1. アプリの概要（spec 6.1）。
  case overview = 1
  /// 2. 同意の確認と参加コード（spec 6.2）。
  case consent
  /// 3. 施設情報（spec 6.3）。
  case facility
  /// 4. 部屋の情報（spec 6.4）。
  case room
  /// 5. 測定条件（spec 6.5）。
  case conditions
  /// 6. iPhone の準備チェック（spec 6.6）。
  case phoneChecklist
  /// 7. 部屋の準備チェック（spec 6.7）。
  case roomChecklist
  /// 8. 位置の確認（spec 6.8。段階 4）。
  case positions
  /// 9. 設置と音量テスト、暗騒音（spec 6.9。段階 5）。
  case setup
  /// 10. 測定（spec 6.10。段階 5）。
  case measurement
  /// 11. 全体の事後確認（spec 6.11。段階 5）。
  case postCheck
  /// 12. 結果の表示（spec 6.12。段階 5）。
  case results
  /// 13. 保存・アップロード（spec 6.13。段階 5・8）。
  case upload

  /// 画面の見出し。
  var title: String {
    switch self {
    case .overview: "このアプリについて"
    case .consent: "同意の確認"
    case .facility: "施設の情報"
    case .room: "部屋の情報"
    case .conditions: "測定の条件"
    case .phoneChecklist: "iPhone の準備"
    case .roomChecklist: "部屋の準備"
    case .positions: "測定する位置"
    case .setup: "設置と音量テスト"
    case .measurement: "測定"
    case .postCheck: "測定後の確認"
    case .results: "結果"
    case .upload: "保存と送信"
    }
  }

  /// 画面の数（進行状況の分母）。
  static var total: Int { allCases.count }

  /// 進行状況の表示（例：「5 / 13」）（spec 6.0）。
  var progressText: String { "\(rawValue) / \(Self.total)" }

  /// 次の画面。最後なら `nil`。
  var next: FlowStep? { FlowStep(rawValue: rawValue + 1) }

  /// 前の画面。最初なら `nil`。
  var previous: FlowStep? { FlowStep(rawValue: rawValue - 1) }

  /// 段階 3 で作り込んだ画面か。false の画面はプレースホルダを出す。
  var isImplemented: Bool { rawValue <= FlowStep.roomChecklist.rawValue }

  /// この画面を作る段階（プレースホルダの表示に使う）。
  var plannedStage: String {
    switch self {
    case .positions: "段階 4"
    case .setup, .measurement, .postCheck, .results: "段階 5"
    case .upload: "段階 5・8"
    default: "段階 3"
    }
  }
}
