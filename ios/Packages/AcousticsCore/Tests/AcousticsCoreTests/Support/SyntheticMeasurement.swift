import Foundation

@testable import AcousticsCore

/// 合成データを作って、本番と同じ手順で解析するための道具（spec 13.1）。
struct SyntheticMeasurement {
  /// テスト用の設定。
  ///
  /// f1、f2、スイープ長は本番の値のままにする。スイープ長を短くすると、励振帯域の
  /// 下端に近い 250 Hz 帯で時間分解能が足りず、T20 が数 % ずれるため。
  /// 繰り返し回数と無音だけを短くして、テストにかかる時間を抑える。
  static func signalParameters(repeats: Int = 1) -> SignalParameters {
    var parameters = SignalParameters.default
    parameters.repeatCount = repeats
    parameters.gapS = 1.5
    parameters.prerollS = 0.3
    return parameters
  }

  static func analysisParameters() -> AnalysisParameters {
    var parameters = AnalysisParameters.default
    parameters.extraction = ImpulseResponseExtraction(prePeakS: 0.1, postPeakS: 2.0)
    return parameters
  }

  var room: SyntheticRoom
  var signal: SignalParameters = SyntheticMeasurement.signalParameters()
  var analysis: AnalysisParameters = SyntheticMeasurement.analysisParameters()
  var mode: MeasurementMode = .dual
  var mounting: MountingMethod = .tripod
  var noiseLevelDbfs: Double? = -80
  var distortion: (second: Double, third: Double)?
  /// 直接音の除去を行うか。`nil` ならモードと設置方法から決める（spec 5.2）。
  var removesDirectSound: Bool?

  /// 逆畳み込み後の信号（方法 1）。
  func deconvolved() throws -> (signal: [Float], excitation: ExcitationSignal) {
    let excitation = try ExcitationSignal(parameters: signal)
    let recording = try room.recording(
      of: excitation.sequence(), noiseLevelDbfs: noiseLevelDbfs, distortion: distortion)
    return (try LinearConvolution.convolve(recording, excitation.inverseFilter), excitation)
  }

  /// 平均インパルス応答まで求める。
  func impulseResponses() throws -> ImpulseResponseSet {
    let (deconvolvedSignal, excitation) = try deconvolved()
    return try ImpulseResponseExtractor.extract(
      deconvolved: deconvolvedSignal, excitation: excitation, mode: mode,
      extraction: analysis.extraction)
  }

  /// 平均インパルス応答の帯域ごとの解析。
  func bandAnalyses() throws -> [BandAnalysis] {
    try bandAnalyses(of: try impulseResponses().average)
  }

  func bandAnalyses(of response: [Float]) throws -> [BandAnalysis] {
    let shouldRemove =
      removesDirectSound
      ?? (DirectSoundRemover.windowMs(
        mode: mode, mounting: mounting, parameters: analysis.directSoundRemoval) != nil)
    let windowMs =
      shouldRemove
      ? DirectSoundRemover.windowMs(
        mode: .single, mounting: mounting, parameters: analysis.directSoundRemoval) : nil
    return try ImpulseResponseAnalyzer.analyze(
      response: response, sampleRateHz: signal.sampleRateHz, signal: signal,
      analysis: analysis, directRemovalMs: windowMs)
  }

  /// 帯域ごとの T20 と真値の相対誤差 [%] を並べた表（報告に使う）。
  static func errorTable(
    _ analyses: [BandAnalysis], truth: [Double: Double], metric: ReverberationTimeMetric = .t20
  ) -> [(band: OctaveBand, measured: Double?, truth: Double?, errorPct: Double?)] {
    analyses.map { analysis in
      let measured = analysis.value(of: metric)
      let trueValue = truth[analysis.band.centerFrequencyHz]
      var errorPct: Double?
      if let measured, let trueValue, trueValue > 0 {
        errorPct = (measured - trueValue) / trueValue * 100
      }
      return (analysis.band, measured, trueValue, errorPct)
    }
  }

  /// 表を人が読める形にする。
  static func describe(
    _ rows: [(band: OctaveBand, measured: Double?, truth: Double?, errorPct: Double?)]
  ) -> String {
    rows.map { row in
      let measured = row.measured.map { String(format: "%.4f", $0) } ?? "—"
      let truth = row.truth.map { String(format: "%.4f", $0) } ?? "—"
      let error = row.errorPct.map { String(format: "%+.2f%%", $0) } ?? "—"
      return "\(row.band.key) Hz: 測定 \(measured) s / 真値 \(truth) s / 誤差 \(error)"
    }.joined(separator: "\n")
  }
}
