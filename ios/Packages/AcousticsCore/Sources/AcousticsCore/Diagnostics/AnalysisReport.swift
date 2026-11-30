import Foundation

/// 検証データに入れる `analysis.json` の内容（spec 15.3.1）。
///
/// 使ったパラメータと、途中の値（切り出し位置、回帰区間、回帰係数など）をすべて残し、
/// パソコン側の独立検証（spec 15.6）と突き合わせられるようにする。
public struct AnalysisReport: Codable, Equatable, Sendable {
  /// 版の情報。
  public struct Versions: Codable, Equatable, Sendable {
    /// アプリのバージョン。
    public var app: String
    /// 設定のバージョン。
    public var config: String
    /// 信号処理のバージョン。
    public var dsp: String

    /// 各項目を指定して作る。
    public init(app: String, config: String, dsp: String = AcousticsCoreVersion.current) {
      self.app = app
      self.config = config
      self.dsp = dsp
    }
  }

  /// 録音と測定の条件。
  public struct Recording: Codable, Equatable, Sendable {
    /// 録音のサンプル数。
    public var sampleCount: Int
    /// サンプリング周波数 [Hz]。
    public var sampleRateHz: Double
    /// 測定モード。
    public var mode: MeasurementMode
    /// 設置方法。
    public var mounting: MountingMethod
    /// 直接音を除去した時間窓 [ms]。除去しなかった場合は `nil`。
    public var directRemovalMs: Double?
    /// 録音側が鳴らした系列にプリロールが含まれるか（spec 4.9）。
    public var includesPreroll: Bool

    private enum CodingKeys: String, CodingKey {
      case sampleCount = "sample_count"
      case sampleRateHz = "sample_rate_hz"
      case mode
      case mounting
      case directRemovalMs = "direct_removal_ms"
      case includesPreroll = "includes_preroll"
    }

    /// 各項目を指定して作る。
    public init(
      sampleCount: Int, sampleRateHz: Double, mode: MeasurementMode, mounting: MountingMethod,
      directRemovalMs: Double?, includesPreroll: Bool
    ) {
      self.sampleCount = sampleCount
      self.sampleRateHz = sampleRateHz
      self.mode = mode
      self.mounting = mounting
      self.directRemovalMs = directRemovalMs
      self.includesPreroll = includesPreroll
    }
  }

  /// インパルス応答の切り出し（spec 15.3.1）。
  public struct Extraction: Codable, Equatable, Sendable {
    /// 各スイープの切り出し開始位置（逆畳み込み後の信号でのサンプル番号）。
    public var starts: [Int]
    /// 切り出した信号の中でのピーク位置。
    public var peakOffset: Int
    /// 切り出した信号の長さ。
    public var length: Int
    /// 2台モードで相互相関により補正したサンプル数。
    public var alignmentShifts: [Int]

    private enum CodingKeys: String, CodingKey {
      case starts
      case peakOffset = "peak_offset"
      case length
      case alignmentShifts = "alignment_shifts"
    }

    /// 各項目を指定して作る。
    public init(starts: [Int], peakOffset: Int, length: Int, alignmentShifts: [Int]) {
      self.starts = starts
      self.peakOffset = peakOffset
      self.length = length
      self.alignmentShifts = alignmentShifts
    }
  }

  /// 指標ごとの回帰の内訳（spec 15.3.1）。
  public struct MetricDetail: Codable, Equatable, Sendable {
    /// 算出した残響時間 [s]。
    public var seconds: Double
    /// 回帰区間の開始時刻 [s]。
    public var startTimeS: Double
    /// 回帰区間の終了時刻 [s]。
    public var endTimeS: Double
    /// 傾き [dB/s]。
    public var slopeDbPerS: Double
    /// 切片 [dB]。
    public var interceptDb: Double
    /// 相関係数。
    public var correlation: Double

    private enum CodingKeys: String, CodingKey {
      case seconds
      case startTimeS = "start_s"
      case endTimeS = "end_s"
      case slopeDbPerS = "slope_db_per_s"
      case interceptDb = "intercept_db"
      case correlation
    }

    /// 算出結果から作る。
    public init(_ result: ReverberationTimeResult) {
      seconds = result.seconds
      startTimeS = result.startTimeS
      endTimeS = result.endTimeS
      slopeDbPerS = result.slopeDbPerS
      interceptDb = result.interceptDb
      correlation = result.correlation
    }
  }

  /// 帯域ごとの内訳（spec 15.3.1）。
  public struct BandDetail: Codable, Equatable, Sendable {
    /// 中心周波数 [Hz]。
    public var centerFrequencyHz: Double
    /// 励振されているか。
    public var excited: Bool
    /// 積分を始めた位置（切り出した信号でのサンプル番号）。
    public var integrationStartIndex: Int
    /// 積分の打ち切り点 [s]（積分の始点から）。
    public var truncationTimeS: Double?
    /// 打ち切り点での暗騒音レベル [dB]（始点を 0 dB とした相対値）。
    public var noiseLevelDb: Double?
    /// 打ち切り点の計算が収束したか。
    public var truncationConverged: Bool?
    /// 指標ごとの内訳。キーは `EDT` / `T20` / `T30`。
    public var metrics: [String: MetricDetail]

    private enum CodingKeys: String, CodingKey {
      case centerFrequencyHz = "center_hz"
      case excited
      case integrationStartIndex = "integration_start_index"
      case truncationTimeS = "truncation_s"
      case noiseLevelDb = "noise_level_db"
      case truncationConverged = "truncation_converged"
      case metrics
    }

    /// 帯域ごとの解析結果から作る。
    public init(_ analysis: BandAnalysis, sampleRateHz: Double) {
      centerFrequencyHz = analysis.band.centerFrequencyHz
      excited = analysis.isExcited
      integrationStartIndex = analysis.integrationStartIndex
      truncationTimeS = analysis.decayCurve.map { Double($0.truncationIndex) / sampleRateHz }
      noiseLevelDb = analysis.decayCurve?.noiseLevelDb
      truncationConverged = analysis.decayCurve?.converged
      metrics = Dictionary(
        uniqueKeysWithValues: analysis.reverberationTimes.map {
          ($0.key.rawValue, MetricDetail($0.value))
        })
    }
  }

  /// 品質チェックの内訳（spec 5.5）。
  public struct QualityDetail: Codable, Equatable, Sendable {
    /// 総合判定。
    public var verdict: QualityCheckResult.Verdict
    /// 音割れの有無。
    public var clipping: Bool
    /// 帯域ごとの使える減衰の幅 [dB]。
    public var decayRangeDb: [String: Double]
    /// 減衰の幅が足りなかった帯域。
    public var insufficientDecayBands: [String]
    /// 帯域ごとの変動係数 [%]。
    public var coefficientOfVariationPct: [String: Double]
    /// 変動係数が大きすぎた帯域。
    public var excessiveVariationBands: [String]
    /// 突発雑音の有無。
    public var impulsiveNoise: Bool
    /// 突発雑音が疑われるスイープの番号。
    public var impulsiveNoiseSweepIndex: Int?

    private enum CodingKeys: String, CodingKey {
      case verdict
      case clipping
      case decayRangeDb = "decay_range_db"
      case insufficientDecayBands = "insufficient_decay_bands"
      case coefficientOfVariationPct = "cv_t20_pct"
      case excessiveVariationBands = "excessive_variation_bands"
      case impulsiveNoise = "impulsive_noise"
      case impulsiveNoiseSweepIndex = "impulsive_noise_sweep_index"
    }

    /// 品質チェックの結果から作る。
    public init(_ result: QualityCheckResult) {
      verdict = result.verdict
      clipping = result.clipping
      decayRangeDb = Dictionary(
        uniqueKeysWithValues: result.decayRangeDb.map { ($0.key.key, $0.value) })
      insufficientDecayBands = result.insufficientDecayBands.map(\.key)
      coefficientOfVariationPct = Dictionary(
        uniqueKeysWithValues: result.coefficientOfVariationPct.map { ($0.key.key, $0.value) })
      excessiveVariationBands = result.excessiveVariationBands.map(\.key)
      impulsiveNoise = result.impulsiveNoise
      impulsiveNoiseSweepIndex = result.impulsiveNoiseSweepIndex
    }
  }

  /// 方法 1 と方法 2 の比較（spec 15.5）。
  public struct MethodComparisonDetail: Codable, Equatable, Sendable {
    /// 帯域ごと・指標ごとの相対誤差 [%]。
    public var differencePct: [String: [String: Double]]
    /// 波形の差のエネルギー比 [dB]。
    public var waveformDifferenceDb: Double
    /// 許容値 [%]。
    public var tolerancePct: Double
    /// 許容値を超えたか。
    public var exceedsTolerance: Bool

    private enum CodingKeys: String, CodingKey {
      case differencePct = "difference_pct"
      case waveformDifferenceDb = "waveform_difference_db"
      case tolerancePct = "tolerance_pct"
      case exceedsTolerance = "exceeds_tolerance"
    }

    /// 比較結果から作る。
    public init(_ comparison: MethodComparison) {
      differencePct = Dictionary(
        uniqueKeysWithValues: comparison.differencePct.map { band, byMetric in
          (
            band.key,
            Dictionary(uniqueKeysWithValues: byMetric.map { ($0.key.rawValue, $0.value) })
          )
        })
      waveformDifferenceDb = comparison.waveformDifferenceDb
      tolerancePct = comparison.tolerancePct
      exceedsTolerance = comparison.exceedsTolerance
    }
  }

  /// 版の情報。
  public var versions: Versions
  /// 使ったパラメータ一式。
  public var parameters: MeasurementParameters
  /// 録音と測定の条件。
  public var recording: Recording
  /// 切り出しの情報。
  public var extraction: Extraction
  /// 帯域ごとの内訳。
  public var bands: [BandDetail]
  /// スイープごと・帯域ごとの T20 [s]。
  public var perSweepT20: [[String: Double]]
  /// 品質チェックの内訳。
  public var quality: QualityDetail
  /// 方法比較（`DEV_TOOLS` 有効時のみ）。
  public var methodComparison: MethodComparisonDetail?

  private enum CodingKeys: String, CodingKey {
    case versions
    case parameters
    case recording
    case extraction
    case bands
    case perSweepT20 = "per_sweep_t20"
    case quality
    case methodComparison = "method_comparison"
  }

  /// 解析結果から組み立てる。
  public init(
    takeAnalysis: TakeAnalysis,
    recordingSampleCount: Int,
    parameters: MeasurementParameters,
    versions: Versions
  ) {
    let sampleRate = takeAnalysis.impulseResponses.sampleRateHz
    self.versions = versions
    self.parameters = parameters
    self.recording = Recording(
      sampleCount: recordingSampleCount, sampleRateHz: sampleRate, mode: takeAnalysis.mode,
      mounting: takeAnalysis.mounting, directRemovalMs: takeAnalysis.directRemovalMs,
      includesPreroll: takeAnalysis.options.includesPreroll)
    self.extraction = Extraction(
      starts: takeAnalysis.impulseResponses.extractionStarts,
      peakOffset: takeAnalysis.impulseResponses.peakOffset,
      length: takeAnalysis.impulseResponses.average.count,
      alignmentShifts: takeAnalysis.impulseResponses.alignmentShifts)
    self.bands = takeAnalysis.bands.map { BandDetail($0, sampleRateHz: sampleRate) }
    self.perSweepT20 = takeAnalysis.perSweepT20.map { values in
      Dictionary(uniqueKeysWithValues: values.map { ($0.key.key, $0.value) })
    }
    self.quality = QualityDetail(takeAnalysis.quality)
    self.methodComparison = takeAnalysis.verification.map {
      MethodComparisonDetail($0.methodComparison)
    }
  }

  /// JSON に書き出す。
  public func jsonData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }
}
