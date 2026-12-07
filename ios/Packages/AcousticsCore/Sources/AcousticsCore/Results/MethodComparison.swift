import Foundation

/// 方法 1 と方法 2 の比較（spec 15.5）。
public struct MethodComparison: Equatable, Sendable {
  /// 帯域ごと・指標ごとの相対誤差 [%]（方法 2 − 方法 1）。
  ///
  /// 励振されていて、かつ減衰レンジが品質チェックの基準を満たす帯域だけを入れる（spec 15.5）。
  /// 雑音に埋もれた帯域では、方法の違いではなく雑音の違いを見てしまうため。
  public let differencePct: [OctaveBand: [ReverberationTimeMetric: Double]]
  /// 時刻ゼロ以降の波形の差のエネルギー比 [dB]。
  public let waveformDifferenceDb: Double
  /// 許容値 [%]。
  public let tolerancePct: Double
  /// 対象の帯域の T20 の差が許容値を超えたか。超えた場合は画面で強調表示する。
  public let exceedsTolerance: Bool

  /// 各要素を指定して作る。
  public init(
    differencePct: [OctaveBand: [ReverberationTimeMetric: Double]],
    waveformDifferenceDb: Double,
    tolerancePct: Double,
    exceedsTolerance: Bool
  ) {
    self.differencePct = differencePct
    self.waveformDifferenceDb = waveformDifferenceDb
    self.tolerancePct = tolerancePct
    self.exceedsTolerance = exceedsTolerance
  }
}

/// 2つの方法の結果を比べる（spec 15.5）。
public enum MethodComparator {
  /// 帯域ごとの指標の差と、波形の差のエネルギー比を求める。
  ///
  /// - Parameter minimumDecayRangeDb: 比較の対象にする減衰レンジの下限 [dB]（spec 15.5、5.5）。
  public static func compare(
    reference: [BandAnalysis],
    other: [BandAnalysis],
    referenceResponse: [Float],
    otherResponse: [Float],
    tolerancePct: Double,
    minimumDecayRangeDb: Double
  ) -> MethodComparison {
    var differences: [OctaveBand: [ReverberationTimeMetric: Double]] = [:]
    var exceeds = false
    let otherByBand = Dictionary(uniqueKeysWithValues: other.map { ($0.band, $0) })

    for analysis in reference where analysis.isExcited {
      // 雑音に埋もれた帯域は比べない（spec 15.5）。方法の違いより雑音の違いが大きく出る。
      guard let range = analysis.decayCurve?.usableRangeDb, range >= minimumDecayRangeDb,
        let counterpart = otherByBand[analysis.band]
      else { continue }
      var byMetric: [ReverberationTimeMetric: Double] = [:]
      for metric in ReverberationTimeMetric.allCases {
        guard let base = analysis.value(of: metric), base > 0,
          let compared = counterpart.value(of: metric)
        else { continue }
        let differencePct = (compared - base) / base * 100
        byMetric[metric] = differencePct
        if metric == .t20, abs(differencePct) > tolerancePct { exceeds = true }
      }
      differences[analysis.band] = byMetric
    }

    return MethodComparison(
      differencePct: differences,
      waveformDifferenceDb: waveformDifferenceDb(referenceResponse, otherResponse),
      tolerancePct: tolerancePct,
      exceedsTolerance: exceeds)
  }

  /// 2つの波形の差のエネルギーを、基準の波形のエネルギーと比べた値 [dB]。
  ///
  /// 実効的な帯域の形が違うぶん振幅がずれるため、エネルギーをそろえてから比べる。
  static func waveformDifferenceDb(_ reference: [Float], _ other: [Float]) -> Double {
    let count = min(reference.count, other.count)
    guard count > 0 else { return .infinity }
    var referenceEnergy = 0.0
    var otherEnergy = 0.0
    for index in 0..<count {
      referenceEnergy += Double(reference[index]) * Double(reference[index])
      otherEnergy += Double(other[index]) * Double(other[index])
    }
    guard referenceEnergy > 0, otherEnergy > 0 else { return .infinity }
    let scale = (referenceEnergy / otherEnergy).squareRoot()
    var differenceEnergy = 0.0
    for index in 0..<count {
      let difference = Double(reference[index]) - scale * Double(other[index])
      differenceEnergy += difference * difference
    }
    return 10 * log10(max(differenceEnergy / referenceEnergy, Double.leastNormalMagnitude))
  }
}
