import Foundation

/// セッション全体の結果（spec 5.6）。
///
/// 端末で計算した**参考値**であり、正式な値は研究者の解析プログラムが生の録音から求める。
public struct SessionResultSummary: Equatable, Sendable {
  /// 帯域ごとの T20 の平均 [s]（各位置の採用テイクの平均）。
  public let t20ByBand: [OctaveBand: Double]
  /// 中音域平均 [s]（500 Hz と 1000 Hz の平均）。どちらかが無効なら `nil`。
  public let midFrequencyT20: Double?

  /// 各要素を指定して作る。
  public init(t20ByBand: [OctaveBand: Double], midFrequencyT20: Double?) {
    self.t20ByBand = t20ByBand
    self.midFrequencyT20 = midFrequencyT20
  }

  /// 画面に出す帯域の中心周波数 [Hz]（spec 5.6）。
  public static let displayFrequenciesHz: [Double] = [500, 1000, 2000, 4000]

  /// 中音域平均に使う帯域の中心周波数 [Hz]。
  public static let midFrequenciesHz: [Double] = [500, 1000]

  /// 画面に出す帯域と値の並び。無効な帯域の値は `nil`（画面では「—」と表示する）。
  public var displayValues: [(band: OctaveBand, t20: Double?)] {
    Self.displayFrequenciesHz.map { frequency in
      let band = OctaveBand(centerFrequencyHz: frequency)
      return (band, t20ByBand[band])
    }
  }
}

/// 位置ごとの結果をセッションの結果にまとめる（spec 5.6）。
public enum SessionResultAggregator {
  /// 採用テイクの帯域ごとの T20 を平均する。
  ///
  /// - Parameter adoptedTakeValues: 位置ごとの採用テイクの帯域別 T20。
  ///   無効な帯域は含めない（含まれていない帯域は平均に入れない）。
  public static func summarize(
    adoptedTakeValues: [[OctaveBand: Double]]
  ) -> SessionResultSummary {
    var sums: [OctaveBand: Double] = [:]
    var counts: [OctaveBand: Int] = [:]
    for values in adoptedTakeValues {
      for (band, value) in values {
        sums[band, default: 0] += value
        counts[band, default: 0] += 1
      }
    }
    var averages: [OctaveBand: Double] = [:]
    for (band, sum) in sums {
      guard let count = counts[band], count > 0 else { continue }
      averages[band] = sum / Double(count)
    }

    let midValues = SessionResultSummary.midFrequenciesHz.compactMap {
      averages[OctaveBand(centerFrequencyHz: $0)]
    }
    let mid =
      midValues.count == SessionResultSummary.midFrequenciesHz.count
      ? midValues.reduce(0, +) / Double(midValues.count) : nil

    return SessionResultSummary(t20ByBand: averages, midFrequencyT20: mid)
  }
}
