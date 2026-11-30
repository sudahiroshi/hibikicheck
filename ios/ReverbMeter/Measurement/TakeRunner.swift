import AcousticsCore
import Foundation

/// 1テイクの測定結果（spec 4.6）。
struct TakeRecord: Sendable {
  /// 生の録音。
  let recording: RecordedAudio
  /// 録音に使った入力の情報（spec 7.3 の `devices.recorder`）。
  let device: AudioDeviceInfo
  /// 使った励振信号。
  let excitation: ExcitationSignal
  /// 解析結果。
  let analysis: TakeAnalysis
}

/// 1つの位置での測定を進める（spec 4.6）。
///
/// 画面には依存しない。音声入出力は `AudioIO` 越しに扱うので、実機でもファイル入力
/// （spec 15.4）でも同じ処理が動く（spec 16.1）。
struct TakeRunner: Sendable {
  /// 測定と解析のパラメータ。
  let parameters: MeasurementParameters
  /// 解析の指定（検証データを残すかなど）。
  let analysisOptions: TakeAnalysisOptions

  /// 再生系列が終わった後も録音を続ける長さ [s]。
  ///
  /// 最後のスイープのインパルス応答を切り出すには、ピークから `postPeakS` ぶんの
  /// 長さが要る。系列の最後の無音（`gapS`）で足りない分と、端末の再生の遅れを見込む。
  var tailDurationS: Double {
    let shortfall = parameters.analysis.extraction.postPeakS - parameters.signal.gapS
    return max(shortfall, 0) + Self.latencyMarginS
  }

  /// 端末の再生・録音の遅れを見込む余裕 [s]。
  private static let latencyMarginS = 0.5

  /// 各項目を指定して作る。
  init(
    parameters: MeasurementParameters = .default,
    analysisOptions: TakeAnalysisOptions = TakeAnalysisOptions()
  ) {
    self.parameters = parameters
    self.analysisOptions = analysisOptions
  }

  /// 1テイクを測定して解析する。
  func run(
    audioIO: any AudioIO, mode: MeasurementMode, mounting: MountingMethod
  ) async throws -> TakeRecord {
    let device = try await audioIO.prepare()
    let excitation = try ExcitationSignal(parameters: parameters.signal)
    let sequence = PlaybackSequence(
      excitation: excitation, includesPreroll: analysisOptions.includesPreroll)

    let recording = try await audioIO.playAndRecord(sequence, tailS: tailDurationS)
    guard !recording.samples.isEmpty else {
      throw AudioIOError.formatUnavailable(description: "録音が空です")
    }

    let analysis = try TakeAnalyzer.analyze(
      recording: recording.samples, excitation: excitation, mode: mode, mounting: mounting,
      parameters: parameters, options: analysisOptions)

    return TakeRecord(
      recording: recording, device: device, excitation: excitation, analysis: analysis)
  }
}
