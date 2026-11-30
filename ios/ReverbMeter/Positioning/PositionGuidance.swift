import Foundation

/// 位置の案内（spec 4.4.3）。
///
/// 「左の壁から x m、入口側の壁から y m」を 0.1 m 単位で示し、歩数の目安を添える。
/// 1 歩の長さと、歩数を出すかどうかは設定値（todo.md 段階 4）。
struct PositionGuidance: Equatable, Sendable {
  /// 左の壁からの距離 [m]（0.1 m 単位）。
  let fromLeftWallM: Double
  /// 入口側の壁からの距離 [m]（0.1 m 単位）。
  let fromEntranceWallM: Double
  /// 左の壁からの歩数。表示しない設定なら `nil`。
  let stepsFromLeftWall: Int?
  /// 入口側の壁からの歩数。表示しない設定なら `nil`。
  let stepsFromEntranceWall: Int?

  /// 位置と部屋から作る。
  init(
    position: MeasurementPosition, room: RoomRecord, parameters: PositioningParameters
  ) {
    let x = position.xM(widthM: room.widthM)
    let y = position.yM(depthM: room.depthM)
    fromLeftWallM = Self.roundToTenth(x)
    fromEntranceWallM = Self.roundToTenth(y)
    if parameters.showsStepCount, parameters.stepLengthM > 0 {
      stepsFromLeftWall = Self.steps(x, stepLengthM: parameters.stepLengthM)
      stepsFromEntranceWall = Self.steps(y, stepLengthM: parameters.stepLengthM)
    } else {
      stepsFromLeftWall = nil
      stepsFromEntranceWall = nil
    }
  }

  /// 画面に出す文面。
  var text: String {
    let left = Self.describe(fromLeftWallM, steps: stepsFromLeftWall)
    let entrance = Self.describe(fromEntranceWallM, steps: stepsFromEntranceWall)
    return "左の壁から \(left)、入口側の壁から \(entrance)"
  }

  private static func describe(_ distanceM: Double, steps: Int?) -> String {
    let distance = String(format: "%.1f m", distanceM)
    guard let steps else { return distance }
    return "\(distance)（約 \(steps) 歩）"
  }

  /// 0.1 m 単位に丸める。
  static func roundToTenth(_ value: Double) -> Double {
    (value * 10).rounded() / 10
  }

  /// 歩数の目安。1 歩に満たない距離も「約 1 歩」とは言わず 0 歩にする。
  static func steps(_ distanceM: Double, stepLengthM: Double) -> Int {
    max(Int((distanceM / stepLengthM).rounded()), 0)
  }
}
