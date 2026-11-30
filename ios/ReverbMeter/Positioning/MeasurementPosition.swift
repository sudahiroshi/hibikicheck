import AcousticsCore
import Foundation

/// 測定位置の役割（spec 4.4.2、7.3 の `positions[].role`）。
enum PositionRole: String, Equatable, Sendable, Codable {
  /// 録音側。1台モードでは唯一の端末なのでこちらを使う。
  case recorder
  /// 再生側（2台モードのみ）。
  case player

  var label: String {
    switch self {
    case .recorder: "録音側"
    case .player: "再生側"
    }
  }
}

/// 位置の決まり方（spec 7.3 の `positions[].source`）。
enum PositionSource: String, Equatable, Sendable, Codable {
  /// 初期配置のまま（spec 4.4.2）。
  case initial
  /// 置き換えた（spec 4.4.4）。
  case replaced
  /// 手動で置いた（spec 4.4.5）。
  case manual
  /// 測定時にずらした（spec 6.10）。
  case adjusted
}

/// 位置の制約（spec 4.4.4）。
enum PositionConstraintKind: String, Equatable, Sendable, CaseIterable, Codable {
  /// 制約 1：壁からの距離。
  case wallDistance = "wall_distance"
  /// 制約 2：切り欠きの内部でなく、切り欠きの辺からも離れている。
  case notchClearance = "notch_clearance"
  /// 制約 3：「測定できない」とされた位置から離れている。
  case rejectedClearance = "rejected_clearance"
  /// 制約 4：反対の役割の位置から離れている（2台モード）。
  case oppositeRoleDistance = "opposite_role_distance"
  /// 制約 5：対称な位置を避ける。
  case symmetry

  /// 画面で注意として出す制約。
  ///
  /// 置ける場所かどうかに関わる 3 つに絞る。
  ///
  /// - 制約 3（測定できない位置から離す）は置き換え先を選ぶときの条件で、
  ///   いま提示している位置には当てはまらない。
  /// - 制約 5（対称性）は spec 4.4.2 の初期値がもともと満たしていない。
  ///   S1 (0.62, 0.79) と S2 (0.41, 0.21) はほぼ点対称で、幅が 10 m 未満の部屋では
  ///   必ず 0.3 m 以内に入るため、注意として出すと常に表示されてしまう。
  ///   置き換え先を選ぶときには spec どおり 5 つすべてを使う。
  static let advisory: Set<PositionConstraintKind> = [
    .wallDistance, .notchClearance, .oppositeRoleDistance,
  ]

  /// 画面に出す説明。
  var label: String {
    switch self {
    case .wallDistance: "壁に近すぎます"
    case .notchClearance: "出っ張りに近すぎます"
    case .rejectedClearance: "測定できない位置に近すぎます"
    case .oppositeRoleDistance: "もう 1 台から近すぎます"
    case .symmetry: "ほかの位置と対称な場所です"
    }
  }
}

/// 測定に使う位置（spec 4.4、7.3 の `positions`）。
///
/// 比率 (fx, fy) を持ち、実寸は部屋の寸法から求める（spec 4.4.1）。
struct MeasurementPosition: Equatable, Sendable, Identifiable {
  /// 記号（2台モードは M1 / M2 / S1 / S2、1台モードは P1〜P4）。
  var label: String
  /// 役割。
  var role: PositionRole
  /// 幅方向の比率（0〜1、左→右）。
  var fx: Double
  /// 奥行き方向の比率（0〜1、入口側→奥）。
  var fy: Double
  /// 決まり方。
  var source: PositionSource
  /// 緩めた制約（spec 4.4.4）。
  var relaxedConstraints: [PositionConstraintKind]
  /// 満たしていない制約（spec 4.4.5）。
  var violations: [PositionConstraintKind]
  /// この位置での設置方法。「机の上に置ける」と答えた場合に設定する（spec 4.4.3）。
  var mounting: MountingMethod?

  var id: String { label }

  /// 各項目を指定して作る。
  init(
    label: String,
    role: PositionRole,
    fx: Double,
    fy: Double,
    source: PositionSource = .initial,
    relaxedConstraints: [PositionConstraintKind] = [],
    violations: [PositionConstraintKind] = [],
    mounting: MountingMethod? = nil
  ) {
    self.label = label
    self.role = role
    self.fx = fx
    self.fy = fy
    self.source = source
    self.relaxedConstraints = relaxedConstraints
    self.violations = violations
    self.mounting = mounting
  }

  /// 左の壁からの距離 [m]。
  func xM(widthM: Double) -> Double { fx * widthM }
  /// 入口側の壁からの距離 [m]。
  func yM(depthM: Double) -> Double { fy * depthM }

  /// 実寸の点。
  func pointM(widthM: Double, depthM: Double) -> RoomPoint {
    RoomPoint(xM: xM(widthM: widthM), yM: yM(depthM: depthM))
  }

  /// `session.json` に書く形にする（spec 7.3）。
  func record(widthM: Double, depthM: Double) -> PositionRecord {
    PositionRecord(
      label: label, role: role.rawValue, fx: fx, fy: fy,
      xM: xM(widthM: widthM), yM: yM(depthM: depthM), source: source.rawValue,
      relaxedConstraints: relaxedConstraints.map(\.rawValue),
      violations: violations.map(\.rawValue))
  }
}

/// 部屋の中の点（実寸、spec 4.4.1）。
struct RoomPoint: Equatable, Sendable {
  /// 左の壁からの距離 [m]。
  var xM: Double
  /// 入口側の壁からの距離 [m]。
  var yM: Double

  /// 2 点の距離 [m]。
  func distance(to other: RoomPoint) -> Double {
    let dx = xM - other.xM
    let dy = yM - other.yM
    return (dx * dx + dy * dy).squareRoot()
  }
}

/// 初期配置（spec 4.4.2）。
enum InitialPositions {
  /// 2台モードで測る組の順（録音側の移動が最小になる順）。
  static let dualPairs: [(recorder: String, player: String)] = [
    ("M1", "S1"), ("M1", "S2"), ("M2", "S2"), ("M2", "S1"),
  ]

  /// 測定モードに応じた初期位置。
  ///
  /// - 2台モード：M1、M2、S1、S2 をそのまま使う。
  /// - 1台モード：P1 = M1、P2 = M2、P3 = S1、P4 = S2 の順に並べ替え、役割は録音側にそろえる。
  static func positions(
    for mode: MeasurementMode, parameters: PositioningParameters
  ) -> [MeasurementPosition] {
    let specified = parameters.initialPositions
    switch mode {
    case .dual:
      return specified.map {
        MeasurementPosition(label: $0.label, role: $0.role, fx: $0.fx, fy: $0.fy)
      }
    case .single:
      // 1台モードの並び（spec 4.4.2）。
      let order = ["M1", "M2", "S1", "S2"]
      return order.enumerated().compactMap { index, label in
        guard let ratio = specified.first(where: { $0.label == label }) else { return nil }
        return MeasurementPosition(
          label: "P\(index + 1)", role: .recorder, fx: ratio.fx, fy: ratio.fy)
      }
    }
  }

  /// 2台モードで測る組の並び（spec 4.4.2、6.10）。
  static func pairLabels(for mode: MeasurementMode) -> [String] {
    switch mode {
    case .dual: dualPairs.map { $0.recorder + $0.player }
    case .single: (1...4).map { "P\($0)" }
    }
  }
}
