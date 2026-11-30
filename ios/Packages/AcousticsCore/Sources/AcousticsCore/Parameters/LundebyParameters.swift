import Foundation

/// 積分の打ち切り点の求め方（Lundeby 法の簡略版、spec 5.4）。
///
/// spec 5.4 は手順の詳細を定めていないため、ここで決めた値を設定で変更できるようにする。
public struct LundebyParameters: Equatable, Sendable {
  /// 二乗応答を平均する区間の長さ [s]。
  public var blockDurationS: Double
  /// 回帰の上端（ピークからの減衰量）[dB]。
  public var regressionUpperDb: Double
  /// 回帰の下端を決める、暗騒音からの余裕 [dB]。
  public var marginAboveNoiseDb: Double
  /// 打ち切り点を決める、暗騒音からの余裕 [dB]。
  public var crosspointMarginDb: Double
  /// 繰り返しの上限。
  public var maximumIterations: Int

  /// 各項目を指定して作る。省略した項目は既定値になる。
  public init(
    blockDurationS: Double = 0.02,
    regressionUpperDb: Double = 0,
    marginAboveNoiseDb: Double = 10,
    crosspointMarginDb: Double = 5,
    maximumIterations: Int = 5
  ) {
    self.blockDurationS = blockDurationS
    self.regressionUpperDb = regressionUpperDb
    self.marginAboveNoiseDb = marginAboveNoiseDb
    self.crosspointMarginDb = crosspointMarginDb
    self.maximumIterations = maximumIterations
  }

  /// 既定値。
  public static let `default` = LundebyParameters()
}

extension LundebyParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case blockDurationS = "block_duration_s"
    case regressionUpperDb = "regression_upper_db"
    case marginAboveNoiseDb = "margin_above_noise_db"
    case crosspointMarginDb = "crosspoint_margin_db"
    case maximumIterations = "max_iterations"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = LundebyParameters.default
    self.init(
      blockDurationS: try container.value(.blockDurationS, fallback.blockDurationS),
      regressionUpperDb: try container.value(.regressionUpperDb, fallback.regressionUpperDb),
      marginAboveNoiseDb: try container.value(.marginAboveNoiseDb, fallback.marginAboveNoiseDb),
      crosspointMarginDb: try container.value(.crosspointMarginDb, fallback.crosspointMarginDb),
      maximumIterations: try container.value(.maximumIterations, fallback.maximumIterations)
    )
  }
}
