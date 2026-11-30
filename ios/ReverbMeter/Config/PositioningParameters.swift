import AcousticsCore
import Foundation

/// 測定位置の提示に関するパラメータ（spec 4.4）。
///
/// 初期値は spec 4.4.2〜4.4.5 のとおり。パイロットの結果で見直せるよう設定値にする
/// （todo.md 段階 4）。
struct PositioningParameters: Equatable, Sendable {
  /// 初期位置（spec 4.4.2）。
  var initialPositions: [InitialPositionRatio]
  /// 壁からの距離 m [m]（spec 4.4.4 の制約 1）。
  var wallMarginM: Double
  /// 狭い部屋での壁からの距離 [m]。
  var narrowWallMarginM: Double
  /// 「狭い部屋」とみなす幅または奥行き [m]。
  var narrowRoomThresholdM: Double
  /// 「測定できない」とされた位置から離す距離 [m]（制約 3）。
  var rejectedClearanceM: Double
  /// 対称性を避けるための距離 [m]（制約 5）。
  var symmetryToleranceM: Double
  /// `d_min` の計算に使う残響時間の仮定 [s]（制約 4）。
  var assumedReverberationTimeS: Double
  /// 音速 [m/s]（制約 4）。
  var speedOfSoundMPerS: Double
  /// 候補比率の刻み。
  var candidateStep: Double
  /// 候補比率の範囲。
  var candidateRange: ClosedRange<Double>
  /// 単純な分数（1/4、1/3、1/2、2/3、3/4）に近すぎる候補を除く幅。
  var simpleFractionTolerance: Double
  /// 置き換えを試みる回数の上限（spec 4.4.3）。
  var maximumReplacementRounds: Int
  /// 歩数の目安に使う 1 歩の長さ [m]（spec 4.4.3）。
  var stepLengthM: Double
  /// 歩数の目安を表示するか（todo.md 段階 4 で採否を決める）。
  var showsStepCount: Bool
  /// 測定時にずらせる距離の上限 [m]（spec 6.10）。
  var maximumAdjustmentM: Double
  /// 手動配置で中心線の帯として示す幅の割合（spec 4.4.5）。
  var centerBandFraction: Double

  /// 各項目を指定して作る。
  init(
    initialPositions: [InitialPositionRatio] = InitialPositionRatio.specified,
    wallMarginM: Double = 1.0,
    narrowWallMarginM: Double = 0.6,
    narrowRoomThresholdM: Double = 2.5,
    rejectedClearanceM: Double = 1.0,
    symmetryToleranceM: Double = 0.3,
    assumedReverberationTimeS: Double = 0.5,
    speedOfSoundMPerS: Double = 343.0,
    candidateStep: Double = 0.01,
    candidateRange: ClosedRange<Double> = 0.10...0.90,
    simpleFractionTolerance: Double = 0.04,
    maximumReplacementRounds: Int = 3,
    stepLengthM: Double = 0.7,
    showsStepCount: Bool = true,
    maximumAdjustmentM: Double = 0.5,
    centerBandFraction: Double = 0.04
  ) {
    self.initialPositions = initialPositions
    self.wallMarginM = wallMarginM
    self.narrowWallMarginM = narrowWallMarginM
    self.narrowRoomThresholdM = narrowRoomThresholdM
    self.rejectedClearanceM = rejectedClearanceM
    self.symmetryToleranceM = symmetryToleranceM
    self.assumedReverberationTimeS = assumedReverberationTimeS
    self.speedOfSoundMPerS = speedOfSoundMPerS
    self.candidateStep = candidateStep
    self.candidateRange = candidateRange
    self.simpleFractionTolerance = simpleFractionTolerance
    self.maximumReplacementRounds = maximumReplacementRounds
    self.stepLengthM = stepLengthM
    self.showsStepCount = showsStepCount
    self.maximumAdjustmentM = maximumAdjustmentM
    self.centerBandFraction = centerBandFraction
  }

  /// 部屋の大きさに応じた壁からの距離 [m]（spec 4.4.4 の制約 1）。
  func wallMarginM(widthM: Double, depthM: Double) -> Double {
    (widthM < narrowRoomThresholdM || depthM < narrowRoomThresholdM)
      ? narrowWallMarginM : wallMarginM
  }

  /// 録音側と再生側を離す距離 `d_min` [m]（spec 4.4.4 の制約 4）。
  ///
  /// `d_min = 2 √( V / (c · T_assume) )`
  func minimumOppositeRoleDistanceM(volumeM3: Double) -> Double {
    guard volumeM3 > 0, speedOfSoundMPerS > 0, assumedReverberationTimeS > 0 else { return 0 }
    return 2 * (volumeM3 / (speedOfSoundMPerS * assumedReverberationTimeS)).squareRoot()
  }
}

/// 初期位置の比率（spec 4.4.2）。
struct InitialPositionRatio: Equatable, Sendable, Codable {
  /// 位置の記号（M1、M2、S1、S2）。
  var label: String
  /// 役割。
  var role: PositionRole
  /// 幅方向の比率。
  var fx: Double
  /// 奥行き方向の比率。
  var fy: Double

  /// spec 4.4.2 の初期値。
  ///
  /// 2台モードの組は M1S1, M1S2, M2S2, M2S1 の順（録音側の移動が最小になる）。
  ///
  /// この 4 つは、spec 4.4.4 の制約（壁からの距離、対称性、2台モードの d_min）を
  /// 保育室として想定される大きさの部屋で満たすように選ばれている。
  static let specified: [InitialPositionRatio] = [
    InitialPositionRatio(label: "M1", role: .recorder, fx: 0.29, fy: 0.62),
    InitialPositionRatio(label: "M2", role: .recorder, fx: 0.71, fy: 0.29),
    InitialPositionRatio(label: "S1", role: .player, fx: 0.62, fy: 0.79),
    InitialPositionRatio(label: "S2", role: .player, fx: 0.44, fy: 0.41),
  ]
}

extension PositioningParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case initialPositions = "initial_positions"
    case wallMarginM = "wall_margin_m"
    case narrowWallMarginM = "narrow_wall_margin_m"
    case narrowRoomThresholdM = "narrow_room_threshold_m"
    case rejectedClearanceM = "rejected_clearance_m"
    case symmetryToleranceM = "symmetry_tolerance_m"
    case assumedReverberationTimeS = "assumed_reverberation_time_s"
    case speedOfSoundMPerS = "speed_of_sound_m_s"
    case candidateStep = "candidate_step"
    case candidateRange = "candidate_range"
    case simpleFractionTolerance = "simple_fraction_tolerance"
    case maximumReplacementRounds = "max_replacement_rounds"
    case stepLengthM = "step_length_m"
    case showsStepCount = "shows_step_count"
    case maximumAdjustmentM = "max_adjustment_m"
    case centerBandFraction = "center_band_fraction"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = PositioningParameters()
    func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
      try container.decodeIfPresent(T.self, forKey: key) ?? fallback
    }
    var range = fallback.candidateRange
    if let bounds = try container.decodeIfPresent([Double].self, forKey: .candidateRange) {
      guard bounds.count == 2, bounds[0] <= bounds[1] else {
        throw DecodingError.dataCorruptedError(
          forKey: .candidateRange, in: container,
          debugDescription: "候補の範囲は [下限, 上限] の 2 要素で指定する")
      }
      range = bounds[0]...bounds[1]
    }
    self.init(
      initialPositions: try value(.initialPositions, fallback.initialPositions),
      wallMarginM: try value(.wallMarginM, fallback.wallMarginM),
      narrowWallMarginM: try value(.narrowWallMarginM, fallback.narrowWallMarginM),
      narrowRoomThresholdM: try value(.narrowRoomThresholdM, fallback.narrowRoomThresholdM),
      rejectedClearanceM: try value(.rejectedClearanceM, fallback.rejectedClearanceM),
      symmetryToleranceM: try value(.symmetryToleranceM, fallback.symmetryToleranceM),
      assumedReverberationTimeS: try value(
        .assumedReverberationTimeS, fallback.assumedReverberationTimeS),
      speedOfSoundMPerS: try value(.speedOfSoundMPerS, fallback.speedOfSoundMPerS),
      candidateStep: try value(.candidateStep, fallback.candidateStep),
      candidateRange: range,
      simpleFractionTolerance: try value(
        .simpleFractionTolerance, fallback.simpleFractionTolerance),
      maximumReplacementRounds: try value(
        .maximumReplacementRounds, fallback.maximumReplacementRounds),
      stepLengthM: try value(.stepLengthM, fallback.stepLengthM),
      showsStepCount: try value(.showsStepCount, fallback.showsStepCount),
      maximumAdjustmentM: try value(.maximumAdjustmentM, fallback.maximumAdjustmentM),
      centerBandFraction: try value(.centerBandFraction, fallback.centerBandFraction))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(initialPositions, forKey: .initialPositions)
    try container.encode(wallMarginM, forKey: .wallMarginM)
    try container.encode(narrowWallMarginM, forKey: .narrowWallMarginM)
    try container.encode(narrowRoomThresholdM, forKey: .narrowRoomThresholdM)
    try container.encode(rejectedClearanceM, forKey: .rejectedClearanceM)
    try container.encode(symmetryToleranceM, forKey: .symmetryToleranceM)
    try container.encode(assumedReverberationTimeS, forKey: .assumedReverberationTimeS)
    try container.encode(speedOfSoundMPerS, forKey: .speedOfSoundMPerS)
    try container.encode(candidateStep, forKey: .candidateStep)
    try container.encode(
      [candidateRange.lowerBound, candidateRange.upperBound], forKey: .candidateRange)
    try container.encode(simpleFractionTolerance, forKey: .simpleFractionTolerance)
    try container.encode(maximumReplacementRounds, forKey: .maximumReplacementRounds)
    try container.encode(stepLengthM, forKey: .stepLengthM)
    try container.encode(showsStepCount, forKey: .showsStepCount)
    try container.encode(maximumAdjustmentM, forKey: .maximumAdjustmentM)
    try container.encode(centerBandFraction, forKey: .centerBandFraction)
  }
}
