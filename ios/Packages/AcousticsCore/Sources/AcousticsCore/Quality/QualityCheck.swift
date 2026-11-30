import Foundation

/// テイクごとの品質チェックの結果（spec 5.5）。
public struct QualityCheckResult: Equatable, Sendable {
  /// 判定。
  public enum Verdict: String, Equatable, Sendable, Codable {
    /// 合格。
    case pass
    /// 注意（理由を示して、進むか再測定かを選ばせる）。
    case warn
    /// 不合格（再測定を強く勧める）。
    case fail
  }

  /// 総合判定。
  public let verdict: Verdict
  /// 録音に音割れがあったか。
  public let clipping: Bool
  /// 帯域ごとの使える減衰の幅 [dB]。
  public let decayRangeDb: [OctaveBand: Double]
  /// 減衰の幅が足りなかった帯域。
  public let insufficientDecayBands: [OctaveBand]
  /// 帯域ごとの 3 本の T20 の変動係数 [%]。
  public let coefficientOfVariationPct: [OctaveBand: Double]
  /// 変動係数が大きすぎた帯域。
  public let excessiveVariationBands: [OctaveBand]
  /// 突発雑音が疑われるか。
  public let impulsiveNoise: Bool
  /// 突発雑音が疑われるスイープの番号（0 始まり）。
  public let impulsiveNoiseSweepIndex: Int?

  /// 各要素を指定して作る。
  public init(
    verdict: Verdict,
    clipping: Bool,
    decayRangeDb: [OctaveBand: Double],
    insufficientDecayBands: [OctaveBand],
    coefficientOfVariationPct: [OctaveBand: Double],
    excessiveVariationBands: [OctaveBand],
    impulsiveNoise: Bool,
    impulsiveNoiseSweepIndex: Int?
  ) {
    self.verdict = verdict
    self.clipping = clipping
    self.decayRangeDb = decayRangeDb
    self.insufficientDecayBands = insufficientDecayBands
    self.coefficientOfVariationPct = coefficientOfVariationPct
    self.excessiveVariationBands = excessiveVariationBands
    self.impulsiveNoise = impulsiveNoise
    self.impulsiveNoiseSweepIndex = impulsiveNoiseSweepIndex
  }
}

/// テイクの品質チェック（spec 5.5）。
///
/// | チェック | 基準（初期値） | 結果 |
/// |---|---|---|
/// | 音割れ | 録音中に \|サンプル\| ≥ 0.999 | 不合格 |
/// | 減衰レンジ | 500 / 1000 / 2000 Hz で 35 dB 以上 | 1 帯域でも満たさなければ不合格 |
/// | 3 回のばらつき | 500〜2000 Hz の T20 の変動係数 10% 以下 | 超えたら注意 |
/// | 突発雑音 | 1 本の後半のエネルギーが残り 2 本の中央値より 6 dB 以上大きい | 注意 |
public enum QualityChecker {
  /// テイクの品質を判定する。
  ///
  /// - Parameters:
  ///   - recording: 生の録音（音割れの判定に使う）。
  ///   - bands: 平均インパルス応答の帯域ごとの解析（減衰の幅の判定に使う）。
  ///   - perSweepT20: スイープごと・帯域ごとの T20（ばらつきの判定に使う）。
  ///   - impulseResponses: 切り出したインパルス応答（突発雑音の判定に使う）。
  ///   - parameters: 判定の基準。
  public static func check(
    recording: [Float],
    bands: [BandAnalysis],
    perSweepT20: [[OctaveBand: Double]],
    impulseResponses: ImpulseResponseSet,
    parameters: QualityCheckParameters
  ) -> QualityCheckResult {
    let clipping = recording.contains { abs($0) >= Float(parameters.clippingThreshold) }

    var decayRange: [OctaveBand: Double] = [:]
    var insufficient: [OctaveBand] = []
    for analysis in bands where analysis.isExcited {
      // 判定の対象は spec 5.5 が指定する帯域だけ。ほかの帯域は値を記録するに留める。
      let isChecked = parameters.decayRangeBandsHz.contains(analysis.band.centerFrequencyHz)
      guard let curve = analysis.decayCurve else {
        if isChecked { insufficient.append(analysis.band) }
        continue
      }
      decayRange[analysis.band] = curve.usableRangeDb
      if isChecked, curve.usableRangeDb < parameters.decayRangeDb {
        insufficient.append(analysis.band)
      }
    }

    var variation: [OctaveBand: Double] = [:]
    var excessive: [OctaveBand] = []
    for band in bands.filter(\.isExcited).map(\.band)
    where parameters.coefficientOfVariationBandsHz.contains(band.centerFrequencyHz) {
      let values = perSweepT20.compactMap { $0[band] }
      guard values.count >= 2, let coefficient = coefficientOfVariationPct(values) else { continue }
      variation[band] = coefficient
      if coefficient > parameters.coefficientOfVariationLimitPct { excessive.append(band) }
    }

    let impulsive = impulsiveNoiseSweep(
      in: impulseResponses, parameters: parameters)

    let verdict: QualityCheckResult.Verdict
    if clipping || !insufficient.isEmpty {
      verdict = .fail
    } else if !excessive.isEmpty || impulsive != nil {
      verdict = .warn
    } else {
      verdict = .pass
    }

    return QualityCheckResult(
      verdict: verdict,
      clipping: clipping,
      decayRangeDb: decayRange,
      insufficientDecayBands: insufficient.sorted(),
      coefficientOfVariationPct: variation,
      excessiveVariationBands: excessive.sorted(),
      impulsiveNoise: impulsive != nil,
      impulsiveNoiseSweepIndex: impulsive)
  }

  /// 変動係数 [%]（標準偏差 ÷ 平均）。
  static func coefficientOfVariationPct(_ values: [Double]) -> Double? {
    guard values.count >= 2 else { return nil }
    let mean = values.reduce(0, +) / Double(values.count)
    guard mean > 0 else { return nil }
    let variance =
      values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
    return variance.squareRoot() / mean * 100
  }

  /// 突発雑音が疑われるスイープを探す（spec 5.5）。
  ///
  /// 3 本のうち 1 本の後半（ピークから一定時間より後）のエネルギーが、
  /// 残りの中央値より一定 dB 以上大きければ、そのスイープの番号を返す。
  static func impulsiveNoiseSweep(
    in set: ImpulseResponseSet, parameters: QualityCheckParameters
  ) -> Int? {
    guard set.responses.count >= 3 else { return nil }
    let start =
      set.peakOffset + Int((parameters.impulsiveNoiseAfterPeakS * set.sampleRateHz).rounded())
    let energies = set.responses.map { response -> Double in
      guard start < response.count else { return 0 }
      return response[start...].reduce(0.0) { $0 + Double($1) * Double($1) }
    }
    for (index, energy) in energies.enumerated() {
      let others = energies.enumerated().filter { $0.offset != index }.map(\.element).sorted()
      guard let median = median(of: others), median > 0, energy > 0 else { continue }
      if 10 * log10(energy / median) >= parameters.impulsiveNoiseDb { return index }
    }
    return nil
  }

  private static func median(of sorted: [Double]) -> Double? {
    guard !sorted.isEmpty else { return nil }
    let middle = sorted.count / 2
    if sorted.count % 2 == 0 { return (sorted[middle - 1] + sorted[middle]) / 2 }
    return sorted[middle]
  }
}
