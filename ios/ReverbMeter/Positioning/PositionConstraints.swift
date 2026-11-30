import AcousticsCore
import Foundation

/// 位置が満たすべき制約の判定（spec 4.4.4）。
///
/// 判定はすべて実寸で行う。
struct PositionConstraintChecker: Sendable {
  /// 対象の部屋。
  let room: RoomRecord
  /// 測定モード。制約 4 は 2台モードだけに効く。
  let mode: MeasurementMode
  /// 判定に使うパラメータ。
  let parameters: PositioningParameters

  /// 壁からの距離 m [m]（狭い部屋では小さくなる）。
  var wallMarginM: Double {
    parameters.wallMarginM(widthM: room.widthM, depthM: room.depthM)
  }

  /// 録音側と再生側を離す距離 `d_min` [m]。
  var minimumOppositeRoleDistanceM: Double {
    parameters.minimumOppositeRoleDistanceM(volumeM3: room.volumeM3)
  }

  /// 満たしていない制約を返す。空なら全部満たしている。
  ///
  /// - Parameters:
  ///   - point: 判定する点（実寸）。
  ///   - role: その位置の役割。
  ///   - adopted: ほかの採用中の位置（自分自身は含めない）。
  ///   - rejected: 「測定できない」とされた位置（実寸）。
  ///   - relaxed: 緩める制約（spec 4.4.4 の緩和）。
  func violations(
    of point: RoomPoint,
    role: PositionRole,
    adopted: [MeasurementPosition],
    rejected: [RoomPoint],
    relaxed: Set<PositionConstraintKind> = []
  ) -> [PositionConstraintKind] {
    var result: [PositionConstraintKind] = []

    // 制約 1：壁からの距離。緩めると狭い部屋と同じ値になる。
    let margin = relaxed.contains(.wallDistance) ? parameters.narrowWallMarginM : wallMarginM
    if distanceToWallsM(point) < margin {
      result.append(.wallDistance)
    }

    // 制約 2：切り欠きの内部でなく、切り欠きの辺からも離れている。
    if let notch = notchRect(), distanceToNotchM(point, notch: notch) < margin {
      result.append(.notchClearance)
    }

    // 制約 3：「測定できない」とされた位置から離れている。
    if rejected.contains(where: { point.distance(to: $0) < parameters.rejectedClearanceM }) {
      result.append(.rejectedClearance)
    }

    // 制約 4：反対の役割の各位置から d_min 以上（2台モードのみ）。
    if mode == .dual, !relaxed.contains(.oppositeRoleDistance) {
      let minimum = minimumOppositeRoleDistanceM
      let opposite = adopted.filter { $0.role != role }
      if opposite.contains(where: {
        point.distance(to: $0.pointM(widthM: room.widthM, depthM: room.depthM)) < minimum
      }) {
        result.append(.oppositeRoleDistance)
      }
    }

    // 制約 5：ほかの位置と、その鏡像も含めて離れている。
    if !relaxed.contains(.symmetry), violatesSymmetry(point, adopted: adopted) {
      result.append(.symmetry)
    }

    return result
  }

  /// 四方の壁までの最短距離 [m]。
  func distanceToWallsM(_ point: RoomPoint) -> Double {
    min(point.xM, room.widthM - point.xM, point.yM, room.depthM - point.yM)
  }

  /// 切り欠きの矩形（実寸）。長方形の部屋では `nil`。
  func notchRect() -> NotchRect? {
    guard room.shape == .notched, let notch = room.notch,
      notch.widthM > 0, notch.depthM > 0
    else { return nil }
    let width = min(notch.widthM, room.widthM)
    let depth = min(notch.depthM, room.depthM)
    switch notch.corner {
    case .leftBack:
      return NotchRect(minX: 0, maxX: width, minY: room.depthM - depth, maxY: room.depthM)
    case .rightBack:
      return NotchRect(
        minX: room.widthM - width, maxX: room.widthM, minY: room.depthM - depth,
        maxY: room.depthM)
    case .leftFront:
      return NotchRect(minX: 0, maxX: width, minY: 0, maxY: depth)
    case .rightFront:
      return NotchRect(minX: room.widthM - width, maxX: room.widthM, minY: 0, maxY: depth)
    }
  }

  /// 切り欠きまでの距離 [m]。内部なら 0。
  func distanceToNotchM(_ point: RoomPoint, notch: NotchRect) -> Double {
    let dx = max(notch.minX - point.xM, 0, point.xM - notch.maxX)
    let dy = max(notch.minY - point.yM, 0, point.yM - notch.maxY)
    return (dx * dx + dy * dy).squareRoot()
  }

  /// 対称性を避ける判定（spec 4.4.4 の制約 5）。
  ///
  /// ほかの採用中の位置 q について、p 自身と p の 3 つの鏡像のいずれも q から離れていること。
  func violatesSymmetry(_ point: RoomPoint, adopted: [MeasurementPosition]) -> Bool {
    let mirrors = [
      point,
      RoomPoint(xM: room.widthM - point.xM, yM: point.yM),
      RoomPoint(xM: point.xM, yM: room.depthM - point.yM),
      RoomPoint(xM: room.widthM - point.xM, yM: room.depthM - point.yM),
    ]
    for other in adopted {
      let q = other.pointM(widthM: room.widthM, depthM: room.depthM)
      if mirrors.contains(where: { $0.distance(to: q) <= parameters.symmetryToleranceM }) {
        return true
      }
    }
    return false
  }
}

/// 切り欠きの矩形（実寸）。
struct NotchRect: Equatable, Sendable {
  /// 左端 [m]。
  var minX: Double
  /// 右端 [m]。
  var maxX: Double
  /// 入口側の端 [m]。
  var minY: Double
  /// 奥側の端 [m]。
  var maxY: Double

  /// 点が内部にあるか。
  func contains(_ point: RoomPoint) -> Bool {
    point.xM >= minX && point.xM <= maxX && point.yM >= minY && point.yM <= maxY
  }
}
