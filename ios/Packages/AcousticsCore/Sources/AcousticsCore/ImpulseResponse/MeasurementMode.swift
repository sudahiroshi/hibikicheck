import Foundation

/// 測定モード（spec 4.3）。
public enum MeasurementMode: String, Equatable, Sendable, Codable, CaseIterable {
  /// 1台の iPhone で再生と録音を同時に行う。
  case single
  /// 録音側と再生側の2台で行う。
  case dual
}

/// 端末の設置方法（spec 4.5）。
public enum MountingMethod: String, Equatable, Sendable, Codable, CaseIterable {
  /// 三脚。
  case tripod
  /// 椅子や机の上。
  case furniture
  /// 手持ち。
  case handheld

  /// 置いたか（手に持っていないか）。直接音の除去の時間窓を選ぶのに使う（spec 5.2）。
  public var isPlaced: Bool { self != .handheld }
}
