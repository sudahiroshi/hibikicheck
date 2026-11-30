import AcousticsCore
import Foundation

/// 「測定できない」とされた位置の置き換え（spec 4.4.4）。
///
/// 候補比率の総当たりから制約を満たすものを選ぶ。候補が無ければ
/// 制約 4 → 制約 1 の順に緩める。結果は決定的（同じ入力なら同じ出力）。
enum PositionReplacer {
  /// 置き換えの結果。
  struct Replacement: Equatable, Sendable {
    /// 新しい位置。
    var position: MeasurementPosition
    /// 緩めた制約。
    var relaxed: [PositionConstraintKind]
  }

  /// 緩和の順序（spec 4.4.4）。制約 4 を先に緩め、それでも無ければ制約 1 を緩める。
  static let relaxationSteps: [[PositionConstraintKind]] = [
    [],
    [.oppositeRoleDistance],
    [.oppositeRoleDistance, .wallDistance],
  ]

  /// 候補比率（spec 4.4.4）。
  ///
  /// 範囲を刻みで割り、単純な分数（1/4、1/3、1/2、2/3、3/4）に近すぎる値を除く。
  static func candidateRatios(_ parameters: PositioningParameters) -> [Double] {
    let simpleFractions = [0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75]
    let step = parameters.candidateStep
    guard step > 0 else { return [] }
    let count = Int(
      ((parameters.candidateRange.upperBound - parameters.candidateRange.lowerBound) / step)
        .rounded())
    return (0...max(count, 0)).compactMap { index -> Double? in
      // 刻みを足し込むと誤差がたまるので、毎回まとめて計算して丸める。
      let value = (parameters.candidateRange.lowerBound + Double(index) * step)
      let rounded = (value * 1000).rounded() / 1000
      guard parameters.candidateRange.contains(rounded) else { return nil }
      // 差も丸めてから比べる。
      //
      // spec 4.4.2 の初期値（0.29、0.71、0.21、0.79）は単純な分数とちょうど 0.04 差で、
      // 「0.04 未満を除く」の境界にある。二進小数のまま比べると 0.29 − 0.25 が
      // 0.04 をわずかに下回り、初期値が候補から外れてしまう。
      let tooClose = simpleFractions.contains {
        let difference = (abs(rounded - $0) * 1000).rounded() / 1000
        return difference < parameters.simpleFractionTolerance
      }
      return tooClose ? nil : rounded
    }
  }

  /// 置き換え先を探す。見つからなければ `nil`（手動配置へ移る）。
  ///
  /// - Parameters:
  ///   - target: 置き換える位置。
  ///   - adopted: ほかの採用中の位置（`target` は含めない）。
  ///   - rejected: 「測定できない」とされた位置。
  ///   - room: 部屋。
  ///   - mode: 測定モード。
  ///   - parameters: パラメータ。
  static func replacement(
    for target: MeasurementPosition,
    adopted: [MeasurementPosition],
    rejected: [MeasurementPosition],
    room: RoomRecord,
    mode: MeasurementMode,
    parameters: PositioningParameters
  ) -> Replacement? {
    let checker = PositionConstraintChecker(room: room, mode: mode, parameters: parameters)
    let ratios = candidateRatios(parameters)
    let rejectedPoints = rejected.map { $0.pointM(widthM: room.widthM, depthM: room.depthM) }
    let originalPoint = target.pointM(widthM: room.widthM, depthM: room.depthM)
    let adoptedPoints = adopted.map { $0.pointM(widthM: room.widthM, depthM: room.depthM) }

    for relaxation in relaxationSteps {
      let relaxed = Set(relaxation)
      var best: (fx: Double, fy: Double, separation: Double, closeness: Double)?

      // 走査順を固定して、同点でも同じ結果になるようにする。
      for fx in ratios {
        for fy in ratios {
          let point = RoomPoint(xM: fx * room.widthM, yM: fy * room.depthM)
          let violations = checker.violations(
            of: point, role: target.role, adopted: adopted, rejected: rejectedPoints,
            relaxed: relaxed)
          guard violations.isEmpty else { continue }

          // 採用中のほかの位置との最小距離が最大になるものを選ぶ。
          let separation =
            adoptedPoints.map { point.distance(to: $0) }.min() ?? Double.greatestFiniteMagnitude
          let closeness = point.distance(to: originalPoint)
          if let current = best {
            let isBetter =
              separation > current.separation + 1e-9
              || (abs(separation - current.separation) <= 1e-9
                && closeness < current.closeness - 1e-9)
            if isBetter { best = (fx, fy, separation, closeness) }
          } else {
            best = (fx, fy, separation, closeness)
          }
        }
      }

      if let best {
        var position = target
        position.fx = best.fx
        position.fy = best.fy
        position.source = .replaced
        position.relaxedConstraints = relaxation
        position.violations = []
        return Replacement(position: position, relaxed: relaxation)
      }
    }
    return nil
  }
}
