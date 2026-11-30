import Foundation

/// 設置方法の案内に使う値（spec 4.5）。
struct MountingParameters: Equatable, Sendable {
  /// 三脚の高さの目安（録音側）[m]。
  var tripodHeightRecorderM: Double
  /// 三脚の高さの目安（再生側）[m]。
  var tripodHeightPlayerM: Double

  /// 各項目を指定して作る。
  init(tripodHeightRecorderM: Double = 1.2, tripodHeightPlayerM: Double = 1.5) {
    self.tripodHeightRecorderM = tripodHeightRecorderM
    self.tripodHeightPlayerM = tripodHeightPlayerM
  }
}

extension MountingParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case tripodHeightRecorderM = "tripod_height_recorder_m"
    case tripodHeightPlayerM = "tripod_height_player_m"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = MountingParameters()
    self.init(
      tripodHeightRecorderM: try container.decodeIfPresent(
        Double.self, forKey: .tripodHeightRecorderM) ?? fallback.tripodHeightRecorderM,
      tripodHeightPlayerM: try container.decodeIfPresent(
        Double.self, forKey: .tripodHeightPlayerM) ?? fallback.tripodHeightPlayerM)
  }
}
