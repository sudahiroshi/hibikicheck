import Foundation

/// 残響時間の算出結果（spec 5.4、15.3.1）。
public struct ReverberationTimeResult: Equatable, Sendable {
  /// 残響時間 [s]（60 dB 減衰に換算した値）。
  public let seconds: Double
  /// 回帰区間の開始時刻 [s]。
  public let startTimeS: Double
  /// 回帰区間の終了時刻 [s]。
  public let endTimeS: Double
  /// 回帰直線の傾き [dB/s]。
  public let slopeDbPerS: Double
  /// 回帰直線の切片 [dB]。
  public let interceptDb: Double
  /// 相関係数。直線からのずれの目安（spec 15.3.1 に記録する）。
  public let correlation: Double

  /// 各要素を指定して作る。
  public init(
    seconds: Double, startTimeS: Double, endTimeS: Double, slopeDbPerS: Double,
    interceptDb: Double, correlation: Double
  ) {
    self.seconds = seconds
    self.startTimeS = startTimeS
    self.endTimeS = endTimeS
    self.slopeDbPerS = slopeDbPerS
    self.interceptDb = interceptDb
    self.correlation = correlation
  }
}

/// 残響時間の指標（spec 5.4）。
public enum ReverberationTimeMetric: String, Equatable, Sendable, CaseIterable {
  /// 初期減衰時間（0 〜 −10 dB）。
  case edt = "EDT"
  /// T20（−5 〜 −25 dB）。
  case t20 = "T20"
  /// T30（−5 〜 −35 dB）。
  case t30 = "T30"

  /// 設定から回帰区間を取り出す。
  public func range(in parameters: DecayParameters) -> ClosedRange<Double> {
    switch self {
    case .edt: parameters.edtRangeDb
    case .t20: parameters.t20RangeDb
    case .t30: parameters.t30RangeDb
    }
  }
}

/// 減衰曲線から残響時間を求める（spec 5.4）。
public enum ReverberationTimeCalculator {
  /// 指定した減衰量の範囲で直線回帰し、60 dB 減衰に換算した時間を返す。
  ///
  /// 必要な減衰が得られていない（曲線が下端に達する前に打ち切られている）場合は `nil`。
  public static func evaluate(
    _ curve: DecayCurve, rangeDb: ClosedRange<Double>
  ) -> ReverberationTimeResult? {
    let upper = rangeDb.upperBound
    let lower = rangeDb.lowerBound
    guard upper > lower else { return nil }
    guard let startIndex = firstIndex(in: curve.levelsDb, atOrBelow: upper),
      let endIndex = firstIndex(in: curve.levelsDb, atOrBelow: lower),
      endIndex > startIndex + 1
    else { return nil }

    let values = curve.levelsDb[startIndex...endIndex]
    let fit = DecayCurveCalculator.leastSquares(values, offset: startIndex)
    let slopeDbPerS = fit.slope * curve.sampleRateHz
    guard slopeDbPerS < 0 else { return nil }

    return ReverberationTimeResult(
      seconds: -60 / slopeDbPerS,
      startTimeS: curve.timeS(atIndex: startIndex),
      endTimeS: curve.timeS(atIndex: endIndex),
      slopeDbPerS: slopeDbPerS,
      interceptDb: fit.intercept,
      correlation: correlation(values, offset: startIndex))
  }

  /// すべての指標を計算する。
  public static func evaluateAll(
    _ curve: DecayCurve, parameters: DecayParameters
  ) -> [ReverberationTimeMetric: ReverberationTimeResult] {
    var results: [ReverberationTimeMetric: ReverberationTimeResult] = [:]
    for metric in ReverberationTimeMetric.allCases {
      if let result = evaluate(curve, rangeDb: metric.range(in: parameters)) {
        results[metric] = result
      }
    }
    return results
  }

  /// 減衰曲線が指定したレベル以下になる最初の位置。
  private static func firstIndex(in levels: [Double], atOrBelow value: Double) -> Int? {
    levels.firstIndex { $0 <= value }
  }

  private static func correlation(_ values: ArraySlice<Double>, offset: Int) -> Double {
    let count = Double(values.count)
    guard count > 1 else { return 0 }
    var sumX = 0.0
    var sumY = 0.0
    for (index, value) in values.enumerated() {
      sumX += Double(index + offset)
      sumY += value
    }
    let meanX = sumX / count
    let meanY = sumY / count
    var covariance = 0.0
    var varianceX = 0.0
    var varianceY = 0.0
    for (index, value) in values.enumerated() {
      let dx = Double(index + offset) - meanX
      let dy = value - meanY
      covariance += dx * dy
      varianceX += dx * dx
      varianceY += dy * dy
    }
    guard varianceX > 0, varianceY > 0 else { return 0 }
    return covariance / (varianceX * varianceY).squareRoot()
  }
}
