import Foundation

/// 部屋の寸法から容積と表面積を求める（spec 6.4）。
///
/// - 傾斜天井は平均高さ（最も高い所と最も低い所の平均）を使う。
/// - 凹凸の部屋の床面積は、外周長方形の面積から切り欠きの面積を引く。
///   **外周長は外周長方形と同じ**として扱う（spec 6.4）。
struct RoomGeometry: Equatable, Sendable {
  /// 幅 W [m]（spec 4.4.1 の x 方向）。
  let widthM: Double
  /// 奥行き D [m]（spec 4.4.1 の y 方向）。
  let depthM: Double
  /// 切り欠き。長方形の部屋では `nil`。
  let notch: Notch?
  /// 天井の高さ [m]。傾斜の場合は平均高さ。
  let ceilingHeightM: Double

  /// 切り欠きの寸法。
  struct Notch: Equatable, Sendable {
    /// 幅 [m]。
    let widthM: Double
    /// 奥行き [m]。
    let depthM: Double

  }

  /// 各項目を指定して作る。
  init(widthM: Double, depthM: Double, notch: Notch? = nil, ceilingHeightM: Double) {
    self.widthM = widthM
    self.depthM = depthM
    self.notch = notch
    self.ceilingHeightM = ceilingHeightM
  }

  /// 傾斜天井の平均高さ [m]。
  static func averageCeilingHeightM(maximumM: Double, minimumM: Double) -> Double {
    (maximumM + minimumM) / 2
  }

  /// 床面積 [m²]。
  var floorAreaM2: Double {
    let rectangle = widthM * depthM
    guard let notch else { return rectangle }
    return max(rectangle - notch.widthM * notch.depthM, 0)
  }

  /// 外周長 [m]。凹凸の部屋でも外周長方形と同じとして扱う（spec 6.4）。
  var perimeterM: Double {
    2 * (widthM + depthM)
  }

  /// 容積 V [m³]。
  var volumeM3: Double {
    floorAreaM2 * ceilingHeightM
  }

  /// 表面積 S [m²]（床＋天井＋壁）。
  var surfaceAreaM2: Double {
    2 * floorAreaM2 + perimeterM * ceilingHeightM
  }
}
