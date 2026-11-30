import AcousticsCore
import Foundation

/// 1 つの位置での 1 テイクの測定と保存（spec 4.6、7.2、7.3）。
struct TakeRecorder: Sendable {
  /// 測定と解析のパラメータ。
  let parameters: MeasurementParameters
  /// 解析の指定（`DEV_TOOLS` 有効時は検証データを残す）。
  let analysisOptions: TakeAnalysisOptions

  /// テイクの結果。
  struct Outcome: Sendable {
    /// `session.json` に積む記録（spec 7.3）。
    var record: TakeRecordJSON
    /// 解析結果（画面の表示と検証データに使う）。
    var take: TakeRecord
  }

  /// 1 テイクを測定し、録音とインパルス応答を保存して記録を作る。
  ///
  /// - Parameters:
  ///   - target: 測る組（1台モードは `P1` など、2台モードは `M1S1` など）。
  ///   - takeNumber: テイク番号（1 始まり）。再測定すると増える（spec 4.6）。
  ///   - mountings: 位置の記号ごとの設置方法（spec 4.5）。
  ///   - recorderVolume: 録音側のシステム音量（spec 7.3）。
  ///   - playerVolume: 再生側のシステム音量（2台モードのみ。spec 4.8）。
  ///   - amplitudeDbfs: 音量テストで決めたデジタル振幅（spec 4.8）。
  func record(
    audioIO: any AudioIO,
    fileStore: any MeasurementFileStoring,
    target: MeasurementTarget,
    takeNumber: Int,
    mode: MeasurementMode,
    mountings: [String: MountingRecord],
    recorderVolume: Float,
    playerVolume: Float?,
    amplitudeDbfs: Double
  ) async throws -> Outcome {
    var measurementParameters = parameters
    measurementParameters.signal.amplitudeDbfs = amplitudeDbfs

    let recorderMounting =
      mountings[target.recorder.label] ?? MountingRecord(method: .tripod)
    let runner = TakeRunner(
      parameters: measurementParameters, analysisOptions: analysisOptions)
    let take = try await runner.run(
      audioIO: audioIO, mode: mode, mounting: recorderMounting.method)

    let recordingName = MeasurementFileNames.recording(
      position: target.label, takeNumber: takeNumber)
    let impulseName = MeasurementFileNames.impulseResponse(
      position: target.label, takeNumber: takeNumber)
    try fileStore.writeRecording(
      take.recording.samples, sampleRateHz: take.recording.sampleRateHz, name: recordingName)
    try fileStore.writeImpulseResponses(take.analysis.impulseResponses, name: impulseName)

    // 2台モードでは録音側と再生側の両方を記録する（spec 7.3）。
    var mountingRecord = ["recorder": recorderMounting]
    var volumeRecord = ["recorder": recorderVolume]
    if let player = target.player {
      mountingRecord["player"] = mountings[player.label] ?? MountingRecord(method: .tripod)
      volumeRecord["player"] = playerVolume ?? 1.0
    }

    let record = TakeRecordJSON(
      takeID: UUID(),
      position: target.label,
      takeNumber: takeNumber,
      adopted: true,
      recordingFile: recordingName,
      impulseResponseFile: impulseName,
      mounting: mountingRecord,
      systemVolume: volumeRecord,
      startedAt: take.recording.startedAt,
      directRemovalMs: take.analysis.directRemovalMs,
      qualityCheck: Self.qualityRecord(take.analysis.quality),
      userReportedNoise: false,
      results: Self.results(take.analysis))

    return Outcome(record: record, take: take)
  }

  /// 品質チェックを記録の形にする（spec 7.3）。
  static func qualityRecord(_ result: QualityCheckResult) -> QualityCheckRecord {
    QualityCheckRecord(
      result: result.verdict.rawValue,
      clipping: result.clipping,
      decayRangeDb: Dictionary(
        uniqueKeysWithValues: result.decayRangeDb.map { ($0.key.key, $0.value) }),
      coefficientOfVariationT20: Dictionary(
        uniqueKeysWithValues: result.coefficientOfVariationPct.map { ($0.key.key, $0.value) }),
      impulsiveNoise: result.impulsiveNoise)
  }

  /// 指標ごと・帯域ごとの結果を記録の形にする（spec 7.3）。
  static func results(_ analysis: TakeAnalysis) -> [String: [String: Double]] {
    var results: [String: [String: Double]] = [:]
    for metric in ReverberationTimeMetric.allCases {
      let values = analysis.values(of: metric)
      guard !values.isEmpty else { continue }
      results[metric.rawValue] = Dictionary(
        uniqueKeysWithValues: values.map { ($0.key.key, $0.value) })
    }
    return results
  }
}
