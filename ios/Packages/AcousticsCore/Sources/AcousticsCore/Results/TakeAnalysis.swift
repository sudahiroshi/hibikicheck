import Foundation

/// 1テイクの解析結果（spec 5 章）。
public struct TakeAnalysis: Sendable {
  /// 測定モード。
  public let mode: MeasurementMode
  /// 設置方法。
  public let mounting: MountingMethod
  /// 切り出したインパルス応答（3 本と平均）。
  public let impulseResponses: ImpulseResponseSet
  /// 平均インパルス応答の帯域ごとの解析。
  public let bands: [BandAnalysis]
  /// スイープごと・帯域ごとの T20（ばらつきの判定に使う。spec 5.5）。
  public let perSweepT20: [[OctaveBand: Double]]
  /// 品質チェックの結果。
  public let quality: QualityCheckResult
  /// 直接音を除去した時間窓 [ms]。除去しなかった場合は `nil`（spec 5.2）。
  public let directRemovalMs: Double?
  /// 検証用に残した中間データ（`DEV_TOOLS` 有効時のみ。spec 15.3）。
  public let verification: TakeVerificationData?
  /// 解析に使った指定。検証データの組み立てで再生系列を復元するために残す。
  public let options: TakeAnalysisOptions

  /// 各要素を指定して作る。
  public init(
    mode: MeasurementMode,
    mounting: MountingMethod,
    impulseResponses: ImpulseResponseSet,
    bands: [BandAnalysis],
    perSweepT20: [[OctaveBand: Double]],
    quality: QualityCheckResult,
    directRemovalMs: Double?,
    verification: TakeVerificationData?,
    options: TakeAnalysisOptions = TakeAnalysisOptions()
  ) {
    self.mode = mode
    self.mounting = mounting
    self.impulseResponses = impulseResponses
    self.bands = bands
    self.perSweepT20 = perSweepT20
    self.quality = quality
    self.directRemovalMs = directRemovalMs
    self.verification = verification
    self.options = options
  }

  /// 帯域ごとの指標の値（励振されていない帯域は `nil`）。
  public func values(of metric: ReverberationTimeMetric) -> [OctaveBand: Double] {
    var values: [OctaveBand: Double] = [:]
    for analysis in bands {
      if let value = analysis.value(of: metric) { values[analysis.band] = value }
    }
    return values
  }
}

/// 検証のために残す中間データ（spec 15.3）。
public struct TakeVerificationData: Sendable {
  /// 方法 1（逆フィルタの畳み込み）の出力。
  public let deconvolved: [Float]
  /// 方法 2（正則化付き周波数領域除算）で切り出したインパルス応答。
  public let spectralImpulseResponses: ImpulseResponseSet
  /// 方法 1 と方法 2 の比較（spec 15.5）。
  public let methodComparison: MethodComparison

  /// 各要素を指定して作る。
  public init(
    deconvolved: [Float], spectralImpulseResponses: ImpulseResponseSet,
    methodComparison: MethodComparison
  ) {
    self.deconvolved = deconvolved
    self.spectralImpulseResponses = spectralImpulseResponses
    self.methodComparison = methodComparison
  }
}

/// 解析の動作の指定。
public struct TakeAnalysisOptions: Equatable, Sendable {
  /// 検証用の中間データと方法比較を残すか（`DEV_TOOLS` 有効時のみ true にする。spec 15.1）。
  public var retainsVerificationData: Bool
  /// 録音側が鳴らした系列にプリロールが含まれるか（2台モードの再生側は含まない。spec 4.9）。
  public var includesPreroll: Bool

  /// 各項目を指定して作る。
  public init(retainsVerificationData: Bool = false, includesPreroll: Bool = true) {
    self.retainsVerificationData = retainsVerificationData
    self.includesPreroll = includesPreroll
  }
}

/// 録音 1 本から結果までをまとめて計算する（spec 5 章）。
///
/// 手順：逆畳み込み（方法 1）→ 各スイープの切り出しと平均 → 帯域ごとの解析
/// → 品質チェック。`DEV_TOOLS` 有効時は方法 2 と比較も行う（spec 15.5）。
public enum TakeAnalyzer {
  /// テイクを解析する。
  public static func analyze(
    recording: [Float],
    excitation: ExcitationSignal,
    mode: MeasurementMode,
    mounting: MountingMethod,
    parameters: MeasurementParameters,
    options: TakeAnalysisOptions = TakeAnalysisOptions()
  ) throws -> TakeAnalysis {
    let sampleRate = excitation.parameters.sampleRateHz
    let deconvolved = try LinearConvolution.convolve(recording, excitation.inverseFilter)
    let set = try ImpulseResponseExtractor.extract(
      deconvolved: deconvolved, excitation: excitation, mode: mode,
      extraction: parameters.analysis.extraction, includesPreroll: options.includesPreroll)

    let directRemovalMs = DirectSoundRemover.windowMs(
      mode: mode, mounting: mounting, parameters: parameters.analysis.directSoundRemoval)
    let bands = try ImpulseResponseAnalyzer.analyze(
      response: set.average, sampleRateHz: sampleRate, signal: excitation.parameters,
      analysis: parameters.analysis, directRemovalMs: directRemovalMs)

    // ばらつきの判定に使う帯域だけ、スイープごとにも計算する（spec 5.5）。
    let variationBands = parameters.analysis.bands.bands.filter { band in
      band.isExcited(by: excitation.parameters)
        && parameters.qualityCheck.coefficientOfVariationBandsHz.contains(band.centerFrequencyHz)
    }
    var perSweepT20: [[OctaveBand: Double]] = []
    for response in set.responses {
      var values: [OctaveBand: Double] = [:]
      for band in variationBands {
        let analysis = try ImpulseResponseAnalyzer.analyze(
          response: response, band: band, sampleRateHz: sampleRate,
          signal: excitation.parameters, analysis: parameters.analysis,
          directRemovalMs: directRemovalMs)
        if let value = analysis.value(of: .t20) { values[band] = value }
      }
      perSweepT20.append(values)
    }

    let quality = QualityChecker.check(
      recording: recording, bands: bands, perSweepT20: perSweepT20, impulseResponses: set,
      parameters: parameters.qualityCheck)

    var verification: TakeVerificationData?
    if options.retainsVerificationData {
      let spectral = try SpectralDeconvolution.deconvolve(
        recording: recording, sweep: excitation.sweep, signal: excitation.parameters,
        regularization: parameters.analysis.regularization)
      let spectralSet = try ImpulseResponseExtractor.extract(
        deconvolved: spectral, excitation: excitation, mode: mode,
        extraction: parameters.analysis.extraction, includesPreroll: options.includesPreroll)
      let spectralBands = try ImpulseResponseAnalyzer.analyze(
        response: spectralSet.average, sampleRateHz: sampleRate, signal: excitation.parameters,
        analysis: parameters.analysis, directRemovalMs: directRemovalMs)
      verification = TakeVerificationData(
        deconvolved: deconvolved,
        spectralImpulseResponses: spectralSet,
        methodComparison: MethodComparator.compare(
          reference: bands, other: spectralBands,
          // spec 15.5 は「時刻ゼロ以降の波形の差」なので、ピークより前は含めない。
          referenceResponse: Array(set.average[set.peakOffset...]),
          otherResponse: Array(spectralSet.average[spectralSet.peakOffset...]),
          tolerancePct: parameters.analysis.methodComparisonTolerancePct,
          minimumDecayRangeDb: parameters.qualityCheck.decayRangeDb))
    }

    return TakeAnalysis(
      mode: mode, mounting: mounting, impulseResponses: set, bands: bands,
      perSweepT20: perSweepT20, quality: quality, directRemovalMs: directRemovalMs,
      verification: verification, options: options)
  }
}
