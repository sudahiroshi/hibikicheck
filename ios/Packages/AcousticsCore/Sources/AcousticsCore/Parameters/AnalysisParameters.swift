import Foundation

/// 端末上の信号処理のパラメータ（spec 5 章、15.5 節）。
public struct AnalysisParameters: Equatable, Sendable {
  /// インパルス応答の切り出し（spec 5.1.3）。
  public var extraction: ImpulseResponseExtraction
  /// 直接音の除去（spec 5.2）。
  public var directSoundRemoval: DirectSoundRemoval
  /// 帯域分割（spec 5.3）。
  public var bands: BandParameters
  /// 減衰曲線と残響時間（spec 5.4）。
  public var decay: DecayParameters
  /// 積分の打ち切り点の求め方（spec 5.4）。
  public var truncation: LundebyParameters
  /// 検証用の方法 2 の正則化（spec 5.1.2）。
  public var regularization: RegularizationParameters
  /// 方法 1 と方法 2 の差の許容値 [%]（spec 15.5。妥当性は todo.md 段階 1）。
  public var methodComparisonTolerancePct: Double

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    extraction: ImpulseResponseExtraction = .init(),
    directSoundRemoval: DirectSoundRemoval = .init(),
    bands: BandParameters = .init(),
    decay: DecayParameters = .init(),
    truncation: LundebyParameters = .default,
    regularization: RegularizationParameters = .init(),
    methodComparisonTolerancePct: Double = 2.0
  ) {
    self.extraction = extraction
    self.directSoundRemoval = directSoundRemoval
    self.bands = bands
    self.decay = decay
    self.truncation = truncation
    self.regularization = regularization
    self.methodComparisonTolerancePct = methodComparisonTolerancePct
  }

  /// spec の初期値。
  public static let `default` = AnalysisParameters()
}

extension AnalysisParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case extraction
    case directSoundRemoval = "direct_removal"
    case bands
    case decay
    case truncation
    case regularization
    case methodComparisonTolerancePct = "method_comparison_tolerance_pct"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = AnalysisParameters.default
    self.init(
      extraction: try container.value(.extraction, fallback.extraction),
      directSoundRemoval: try container.value(.directSoundRemoval, fallback.directSoundRemoval),
      bands: try container.value(.bands, fallback.bands),
      decay: try container.value(.decay, fallback.decay),
      truncation: try container.value(.truncation, fallback.truncation),
      regularization: try container.value(.regularization, fallback.regularization),
      methodComparisonTolerancePct: try container.value(
        .methodComparisonTolerancePct, fallback.methodComparisonTolerancePct)
    )
  }
}

/// インパルス応答の切り出し範囲（spec 5.1.3）。
public struct ImpulseResponseExtraction: Equatable, Sendable {
  /// ピークの何秒前から切り出すか [s]。
  public var prePeakS: Double
  /// ピークの何秒後まで切り出すか [s]。
  public var postPeakS: Double

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(prePeakS: Double = 0.1, postPeakS: Double = 3.0) {
    self.prePeakS = prePeakS
    self.postPeakS = postPeakS
  }
}

extension ImpulseResponseExtraction: Codable {
  private enum CodingKeys: String, CodingKey {
    case prePeakS = "pre_peak_s"
    case postPeakS = "post_peak_s"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = ImpulseResponseExtraction()
    self.init(
      prePeakS: try container.value(.prePeakS, fallback.prePeakS),
      postPeakS: try container.value(.postPeakS, fallback.postPeakS)
    )
  }
}

/// 直接音を除去する時間窓 [ms]（spec 5.2。妥当性は todo.md 段階 5）。
public struct DirectSoundRemoval: Equatable, Sendable {
  /// 1台モードで三脚・机などに置いた場合 [ms]。
  public var singleDevicePlacedMs: Double
  /// 1台モードで手持ちの場合 [ms]。
  public var singleDeviceHandheldMs: Double

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(singleDevicePlacedMs: Double = 2.0, singleDeviceHandheldMs: Double = 4.0) {
    self.singleDevicePlacedMs = singleDevicePlacedMs
    self.singleDeviceHandheldMs = singleDeviceHandheldMs
  }
}

extension DirectSoundRemoval: Codable {
  private enum CodingKeys: String, CodingKey {
    case singleDevicePlacedMs = "single_placed_ms"
    case singleDeviceHandheldMs = "single_handheld_ms"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = DirectSoundRemoval()
    self.init(
      singleDevicePlacedMs: try container.value(
        .singleDevicePlacedMs, fallback.singleDevicePlacedMs),
      singleDeviceHandheldMs: try container.value(
        .singleDeviceHandheldMs, fallback.singleDeviceHandheldMs)
    )
  }
}

/// オクターブバンド分割（spec 5.3）。
public struct BandParameters: Equatable, Sendable {
  /// 中心周波数 [Hz]。
  public var centerFrequenciesHz: [Double]
  /// 帯域通過フィルタの次数（バターワース）。
  public var filterOrder: Int

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    centerFrequenciesHz: [Double] = [125, 250, 500, 1000, 2000, 4000],
    filterOrder: Int = 6
  ) {
    self.centerFrequenciesHz = centerFrequenciesHz
    self.filterOrder = filterOrder
  }
}

extension BandParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case centerFrequenciesHz = "center_frequencies_hz"
    case filterOrder = "filter_order"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = BandParameters()
    self.init(
      centerFrequenciesHz: try container.value(
        .centerFrequenciesHz, fallback.centerFrequenciesHz),
      filterOrder: try container.value(.filterOrder, fallback.filterOrder)
    )
  }
}

/// 減衰曲線からの残響時間の算出（spec 5.4）。
public struct DecayParameters: Equatable, Sendable {
  /// EDT の回帰区間 [dB]（減衰量、負の値）。
  public var edtRangeDb: ClosedRange<Double>
  /// T20 の回帰区間 [dB]。
  public var t20RangeDb: ClosedRange<Double>
  /// T30 の回帰区間 [dB]。
  public var t30RangeDb: ClosedRange<Double>
  /// 積分を始める点を決めるしきい値（ピークからの下がり幅）[dB]。
  ///
  /// ピークより手前でこの値を最初に超える点から積分する。帯域通過フィルタや帯域制限
  /// されたインパルスは立ち上がりを時間方向に広げるため、ピークそのものから積分すると
  /// 立ち上がりのエネルギーが抜ける（ISO 3382-1 の考え方）。
  public var integrationStartBelowPeakDb: Double

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    edtRangeDb: ClosedRange<Double> = -10...0,
    t20RangeDb: ClosedRange<Double> = -25...(-5),
    t30RangeDb: ClosedRange<Double> = -35...(-5),
    integrationStartBelowPeakDb: Double = 20
  ) {
    self.edtRangeDb = edtRangeDb
    self.t20RangeDb = t20RangeDb
    self.t30RangeDb = t30RangeDb
    self.integrationStartBelowPeakDb = integrationStartBelowPeakDb
  }
}

extension DecayParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case edtRangeDb = "edt_range_db"
    case t20RangeDb = "t20_range_db"
    case t30RangeDb = "t30_range_db"
    case integrationStartBelowPeakDb = "integration_start_below_peak_db"
  }

  /// JSON では `[下限, 上限]` の配列で表す（例：T20 は `[-25, -5]`）。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = DecayParameters()
    func range(_ key: CodingKeys, _ fallback: ClosedRange<Double>) throws -> ClosedRange<Double> {
      guard let bounds = try container.decodeIfPresent([Double].self, forKey: key) else {
        return fallback
      }
      guard bounds.count == 2, bounds[0] <= bounds[1] else {
        throw DecodingError.dataCorruptedError(
          forKey: key, in: container,
          debugDescription: "減衰区間は [下限, 上限] の 2 要素で指定する")
      }
      return bounds[0]...bounds[1]
    }
    self.init(
      edtRangeDb: try range(.edtRangeDb, fallback.edtRangeDb),
      t20RangeDb: try range(.t20RangeDb, fallback.t20RangeDb),
      t30RangeDb: try range(.t30RangeDb, fallback.t30RangeDb),
      integrationStartBelowPeakDb: try container.value(
        .integrationStartBelowPeakDb, fallback.integrationStartBelowPeakDb)
    )
  }

  /// 減衰区間を `[下限, 上限]` の配列として書き出す。
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode([edtRangeDb.lowerBound, edtRangeDb.upperBound], forKey: .edtRangeDb)
    try container.encode([t20RangeDb.lowerBound, t20RangeDb.upperBound], forKey: .t20RangeDb)
    try container.encode([t30RangeDb.lowerBound, t30RangeDb.upperBound], forKey: .t30RangeDb)
    try container.encode(integrationStartBelowPeakDb, forKey: .integrationStartBelowPeakDb)
  }
}

/// 検証用の正則化付き周波数領域除算（方法 2）の正則化（spec 5.1.2）。
public struct RegularizationParameters: Equatable, Sendable {
  /// スイープの帯域内での ε（|X(f)|² の帯域内最大値に対する比）。
  public var inBandEpsilonRatio: Double
  /// 帯域外での ε（同上）。
  public var outOfBandEpsilonRatio: Double
  /// 帯域内外をつなぐ遷移幅 [オクターブ]。
  public var transitionOctaves: Double

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(
    inBandEpsilonRatio: Double = 1e-6,
    outOfBandEpsilonRatio: Double = 1.0,
    transitionOctaves: Double = 1.0 / 6.0
  ) {
    self.inBandEpsilonRatio = inBandEpsilonRatio
    self.outOfBandEpsilonRatio = outOfBandEpsilonRatio
    self.transitionOctaves = transitionOctaves
  }
}

extension RegularizationParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case inBandEpsilonRatio = "in_band_epsilon_ratio"
    case outOfBandEpsilonRatio = "out_of_band_epsilon_ratio"
    case transitionOctaves = "transition_octaves"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = RegularizationParameters()
    self.init(
      inBandEpsilonRatio: try container.value(.inBandEpsilonRatio, fallback.inBandEpsilonRatio),
      outOfBandEpsilonRatio: try container.value(
        .outOfBandEpsilonRatio, fallback.outOfBandEpsilonRatio),
      transitionOctaves: try container.value(.transitionOctaves, fallback.transitionOctaves)
    )
  }
}
