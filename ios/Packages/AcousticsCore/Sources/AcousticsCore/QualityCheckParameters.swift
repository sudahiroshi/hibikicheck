import Foundation

/// テイクごとの品質チェックの基準（spec 5.5。妥当性は todo.md 段階 5）。
public struct QualityCheckParameters: Equatable, Sendable {
  /// 音割れとみなすサンプルの絶対値（正規化振幅）。
  public var clippingThreshold: Double
  /// 必要な減衰レンジ [dB]。
  public var decayRangeDb: Double
  /// 減衰レンジを確認する帯域の中心周波数 [Hz]。
  public var decayRangeBandsHz: [Double]
  /// 3本のばらつき（T20 の変動係数）の上限 [%]。
  public var coefficientOfVariationLimitPct: Double
  /// ばらつきを確認する帯域の中心周波数 [Hz]。
  public var coefficientOfVariationBandsHz: [Double]
  /// 突発雑音とみなすエネルギー差 [dB]。
  public var impulsiveNoiseDb: Double
  /// 突発雑音を評価する区間の開始（ピークからの経過時間）[s]。
  public var impulsiveNoiseAfterPeakS: Double

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    clippingThreshold: Double = 0.999,
    decayRangeDb: Double = 35,
    decayRangeBandsHz: [Double] = [500, 1000, 2000],
    coefficientOfVariationLimitPct: Double = 10,
    coefficientOfVariationBandsHz: [Double] = [500, 1000, 2000],
    impulsiveNoiseDb: Double = 6,
    impulsiveNoiseAfterPeakS: Double = 1.0
  ) {
    self.clippingThreshold = clippingThreshold
    self.decayRangeDb = decayRangeDb
    self.decayRangeBandsHz = decayRangeBandsHz
    self.coefficientOfVariationLimitPct = coefficientOfVariationLimitPct
    self.coefficientOfVariationBandsHz = coefficientOfVariationBandsHz
    self.impulsiveNoiseDb = impulsiveNoiseDb
    self.impulsiveNoiseAfterPeakS = impulsiveNoiseAfterPeakS
  }

  /// spec の初期値。
  public static let `default` = QualityCheckParameters()
}

extension QualityCheckParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case clippingThreshold = "clipping_threshold"
    case decayRangeDb = "decay_range_db"
    case decayRangeBandsHz = "decay_range_bands_hz"
    case coefficientOfVariationLimitPct = "cv_limit_pct"
    case coefficientOfVariationBandsHz = "cv_bands_hz"
    case impulsiveNoiseDb = "impulsive_noise_db"
    case impulsiveNoiseAfterPeakS = "impulsive_noise_after_peak_s"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = QualityCheckParameters.default
    self.init(
      clippingThreshold: try container.value(.clippingThreshold, fallback.clippingThreshold),
      decayRangeDb: try container.value(.decayRangeDb, fallback.decayRangeDb),
      decayRangeBandsHz: try container.value(.decayRangeBandsHz, fallback.decayRangeBandsHz),
      coefficientOfVariationLimitPct: try container.value(
        .coefficientOfVariationLimitPct, fallback.coefficientOfVariationLimitPct),
      coefficientOfVariationBandsHz: try container.value(
        .coefficientOfVariationBandsHz, fallback.coefficientOfVariationBandsHz),
      impulsiveNoiseDb: try container.value(.impulsiveNoiseDb, fallback.impulsiveNoiseDb),
      impulsiveNoiseAfterPeakS: try container.value(
        .impulsiveNoiseAfterPeakS, fallback.impulsiveNoiseAfterPeakS)
    )
  }
}
