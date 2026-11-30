import Foundation

/// 直接音の除去（spec 5.2）。
///
/// 1台モードでは再生と録音が同じ端末なので直接音が支配的になり、
/// そのままシュレーダー積分にかけると減衰曲線の始まりが歪む。
/// ピーク位置から一定時間をゼロにしてから積分する。
///
/// **生のインパルス応答ファイルには適用しない**（spec 5.2、7.2）。
public enum DirectSoundRemover {
  /// 測定モードと設置方法から、除去する時間窓を決める（spec 5.2）。
  ///
  /// 2台モードでは除去しないため `nil` を返す。
  public static func windowMs(
    mode: MeasurementMode, mounting: MountingMethod, parameters: DirectSoundRemoval
  ) -> Double? {
    switch mode {
    case .dual:
      return nil
    case .single:
      return mounting.isPlaced
        ? parameters.singleDevicePlacedMs : parameters.singleDeviceHandheldMs
    }
  }

  /// ピーク位置から `windowMs` 分をゼロにする。
  public static func remove(
    from response: [Float], peakIndex: Int, windowMs: Double, sampleRateHz: Double
  ) -> [Float] {
    guard windowMs > 0, sampleRateHz > 0 else { return response }
    var result = response
    let count = Int((windowMs / 1000 * sampleRateHz).rounded())
    let start = max(peakIndex, 0)
    let end = min(start + count, result.count)
    guard start < end else { return response }
    for index in start..<end { result[index] = 0 }
    return result
  }
}
