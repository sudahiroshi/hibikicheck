import Foundation

/// 直接音の除去（spec 5.2）。
///
/// 1台モードでは再生と録音が同じ端末なので直接音が支配的になり、
/// そのままシュレーダー積分にかけると減衰曲線の始まりが歪む。
/// 帯域分割の後、応答の先頭からピーク位置 + 一定時間までをゼロにしてから積分する。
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

  /// 応答の先頭からピーク位置 + `windowMs` 分までをゼロにする。
  ///
  /// ピーク以降だけをゼロにしないのは、帯域フィルタを時間反転してかける（spec 5.3）ため、
  /// 直接音のエネルギーがピークより前にも広がるため。ピーク直前に残ったそれが残響の尾部を
  /// 上回ると、T20 の回帰区間が直接音の落ち込みに入り、残響ではなく直接音の傾きを測ってしまう。
  /// ピークより前に残響はまだ届いていないので、先頭からゼロにしても失うものはない。
  public static func remove(
    from response: [Float], peakIndex: Int, windowMs: Double, sampleRateHz: Double
  ) -> [Float] {
    guard windowMs > 0, sampleRateHz > 0 else { return response }
    var result = response
    let count = Int((windowMs / 1000 * sampleRateHz).rounded())
    let end = min(max(peakIndex, 0) + count, result.count)
    guard end > 0 else { return response }
    for index in 0..<end { result[index] = 0 }
    return result
  }
}
