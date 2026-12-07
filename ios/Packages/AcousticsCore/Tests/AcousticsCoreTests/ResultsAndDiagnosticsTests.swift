import Foundation
import Testing

@testable import AcousticsCore

/// セッションの結果集計（spec 5.6）。
@Suite("結果の集計")
struct SessionResultSummaryTests {
  private func band(_ frequency: Double) -> OctaveBand {
    OctaveBand(centerFrequencyHz: frequency)
  }

  @Test("採用テイクの T20 を帯域ごとに平均する")
  func averagesAdoptedTakes() {
    let summary = SessionResultAggregator.summarize(adoptedTakeValues: [
      [band(500): 0.60, band(1000): 0.50, band(2000): 0.40],
      [band(500): 0.70, band(1000): 0.60, band(2000): 0.50],
    ])
    #expect(abs((summary.t20ByBand[band(500)] ?? 0) - 0.65) < 1e-9)
    #expect(abs((summary.t20ByBand[band(1000)] ?? 0) - 0.55) < 1e-9)
    #expect(abs((summary.midFrequencyT20 ?? 0) - 0.60) < 1e-9)
  }

  @Test("無効な帯域は平均に入れない")
  func skipsMissingBands() {
    let summary = SessionResultAggregator.summarize(adoptedTakeValues: [
      [band(500): 0.60, band(1000): 0.50],
      [band(500): 0.80],
    ])
    #expect(abs((summary.t20ByBand[band(500)] ?? 0) - 0.70) < 1e-9)
    #expect(abs((summary.t20ByBand[band(1000)] ?? 0) - 0.50) < 1e-9)
  }

  @Test("中音域平均は 500 Hz と 1000 Hz が両方そろったときだけ出す（spec 5.6）")
  func midFrequencyNeedsBothBands() {
    let summary = SessionResultAggregator.summarize(adoptedTakeValues: [[band(500): 0.60]])
    #expect(summary.midFrequencyT20 == nil)
  }

  @Test("画面に出す帯域は 500〜4000 Hz（spec 5.6）")
  func displayBands() {
    let summary = SessionResultAggregator.summarize(adoptedTakeValues: [
      [band(250): 0.90, band(500): 0.60, band(1000): 0.50]
    ])
    let values = summary.displayValues
    #expect(values.map(\.band.key) == ["500", "1000", "2000", "4000"])
    #expect(values[2].t20 == nil)
    #expect(values[3].t20 == nil)
  }
}

/// 方法比較と検証データ（spec 15.3、15.5）。
@Suite("検証データ")
struct VerificationTests {
  private func parameters() -> MeasurementParameters {
    var parameters = MeasurementParameters.default
    parameters.signal = SyntheticMeasurement.signalParameters(repeats: 3)
    parameters.analysis = SyntheticMeasurement.analysisParameters()
    return parameters
  }

  private func analyze() throws -> (
    analysis: TakeAnalysis, excitation: ExcitationSignal, recording: [Float],
    parameters: MeasurementParameters
  ) {
    let parameters = parameters()
    let excitation = try ExcitationSignal(parameters: parameters.signal)
    var room = SyntheticRoom(
      reverberationTimes: [250: 0.70, 1000: 0.55, 4000: 0.35], durationS: 2.0)
    room.content = .tone
    let recording = try room.recording(of: excitation.sequence(), noiseLevelDbfs: -80)
    let analysis = try TakeAnalyzer.analyze(
      recording: recording, excitation: excitation, mode: .dual, mounting: .tripod,
      parameters: parameters, options: TakeAnalysisOptions(retainsVerificationData: true))
    return (analysis, excitation, recording, parameters)
  }

  @Test("方法 1 と方法 2 の差が許容値に収まる（spec 15.5）")
  func methodComparison() throws {
    let (analysis, _, _, _) = try analyze()
    let comparison = try #require(analysis.verification?.methodComparison)
    #expect(comparison.tolerancePct == 2.0)
    for (band, byMetric) in comparison.differencePct {
      if let difference = byMetric[.t20] {
        #expect(abs(difference) <= 2, "\(band.key) Hz の T20 の差 \(difference)%")
      }
    }
    #expect(!comparison.exceedsTolerance)
    // 波形の差は有限の値になる（実効的な帯域の形が違うぶん 0 にはならない）。
    #expect(comparison.waveformDifferenceDb.isFinite)
  }

  @Test("減衰レンジが足りない帯域は方法比較の対象から外れる（spec 15.5）")
  func methodComparisonSkipsNoisyBands() throws {
    var parameters = parameters()
    // どの帯域も満たせない値にして、対象から全部外れることを見る。
    parameters.qualityCheck.decayRangeDb = 500
    let excitation = try ExcitationSignal(parameters: parameters.signal)
    var room = SyntheticRoom(
      reverberationTimes: [250: 0.70, 1000: 0.55, 4000: 0.35], durationS: 2.0)
    room.content = .tone
    let recording = try room.recording(of: excitation.sequence(), noiseLevelDbfs: -80)
    let analysis = try TakeAnalyzer.analyze(
      recording: recording, excitation: excitation, mode: .dual, mounting: .tripod,
      parameters: parameters, options: TakeAnalysisOptions(retainsVerificationData: true))

    let comparison = try #require(analysis.verification?.methodComparison)
    #expect(comparison.differencePct.isEmpty)
    #expect(!comparison.exceedsTolerance)
  }

  @Test("波形の差のエネルギー比の計算")
  func waveformDifference() {
    let reference: [Float] = [1, 0, -1, 0]
    #expect(MethodComparator.waveformDifferenceDb(reference, reference) < -100)
    // 振幅だけが違う場合はエネルギーをそろえてから比べるので差は出ない。
    #expect(MethodComparator.waveformDifferenceDb(reference, reference.map { $0 * 3 }) < -100)
    let different: [Float] = [0, 1, 0, -1]
    #expect(MethodComparator.waveformDifferenceDb(reference, different) > -1)
  }

  @Test("検証データに spec 15.3 のファイルがそろう")
  func bundleContents() throws {
    let (analysis, excitation, recording, parameters) = try analyze()
    let report = AnalysisReport(
      takeAnalysis: analysis, recordingSampleCount: recording.count, parameters: parameters,
      versions: AnalysisReport.Versions(app: "0.1.0", config: "test"))
    let bundle = try VerificationBundleBuilder.build(
      takeAnalysis: analysis, excitation: excitation, recording: recording, report: report)

    let names = Set(bundle.files.map(\.name))
    #expect(names.contains("excitation.wav"))
    #expect(names.contains("inverse_filter.wav"))
    #expect(names.contains("rec.wav"))
    #expect(names.contains("ir.wav"))
    #expect(names.contains("ir_spectral.wav"))
    #expect(names.contains("analysis.json"))
    for frequency in [125, 250, 500, 1000, 2000, 4000] {
      #expect(names.contains("ir_band_\(frequency).wav"))
      #expect(names.contains("decay_\(frequency).csv"))
    }
  }

  @Test("インパルス応答のファイルは 4ch、帯域ごとのファイルは 2ch（spec 7.2、15.3）")
  func bundleChannelLayout() throws {
    let (analysis, excitation, recording, parameters) = try analyze()
    let report = AnalysisReport(
      takeAnalysis: analysis, recordingSampleCount: recording.count, parameters: parameters,
      versions: AnalysisReport.Versions(app: "0.1.0", config: "test"))
    let bundle = try VerificationBundleBuilder.build(
      takeAnalysis: analysis, excitation: excitation, recording: recording, report: report)

    func signal(_ name: String) throws -> MultichannelSignal {
      let file = try #require(bundle.files.first { $0.name == name })
      return try WaveFile.decode(file.data)
    }
    #expect(try signal("ir.wav").channelCount == 4)
    #expect(try signal("ir_spectral.wav").channelCount == 4)
    #expect(try signal("ir_band_1000.wav").channelCount == 2)
    #expect(try signal("rec.wav").channelCount == 1)
    #expect(try signal("rec.wav").frameCount == recording.count)
  }

  @Test("analysis.json に使ったパラメータと途中の値が入る（spec 15.3.1）")
  func analysisJSON() throws {
    let (analysis, _, recording, parameters) = try analyze()
    let report = AnalysisReport(
      takeAnalysis: analysis, recordingSampleCount: recording.count, parameters: parameters,
      versions: AnalysisReport.Versions(app: "0.1.0", config: "test"))
    let data = try report.jsonData()
    let object = try #require(
      try JSONSerialization.jsonObject(with: data) as? [String: Any])

    #expect(
      (object["versions"] as? [String: Any])?["dsp"] as? String == AcousticsCoreVersion.current)
    #expect(object["parameters"] != nil)
    #expect(object["method_comparison"] != nil)
    let bands = try #require(object["bands"] as? [[String: Any]])
    #expect(bands.count == 6)
    let excited = bands.filter { ($0["excited"] as? Bool) == true }
    #expect(excited.count == 5)
    let thousand = try #require(bands.first { ($0["center_hz"] as? Double) == 1000 })
    let metrics = try #require(thousand["metrics"] as? [String: Any])
    let t20 = try #require(metrics["T20"] as? [String: Any])
    #expect(t20["slope_db_per_s"] != nil)
    #expect(t20["correlation"] != nil)
    #expect(t20["start_s"] != nil)

    // 読み戻せる（パソコン側の独立検証が同じ形で読む、spec 15.6）。
    let decoded = try JSONDecoder().decode(AnalysisReport.self, from: data)
    #expect(decoded.parameters == parameters)
    #expect(decoded.bands.count == 6)
  }

  @Test("減衰曲線の CSV は time_s と level_db の 2 列（spec 15.3）")
  func decayCSV() throws {
    let curve = DecayCurve(
      levelsDb: Array(stride(from: 0.0, to: -40.0, by: -0.001)), sampleRateHz: 48_000,
      truncationIndex: 40_000, noiseLevelDb: -45, converged: true)
    let text = String(decoding: VerificationBundleBuilder.decayCSV(curve), as: UTF8.self)
    let lines = text.split(separator: "\n")
    #expect(lines.first == "time_s,level_db")
    #expect(lines.count > 2)
    let columns = lines[1].split(separator: ",")
    #expect(columns.count == 2)
  }
}

/// 暗騒音のレベル。
@Suite("暗騒音のレベル")
struct NoiseLevelTests {
  @Test("実効値のレベルを求める")
  func overallLevel() {
    // 振幅 0.1 の正弦波の実効値は 0.1/√2 なので約 −23 dBFS。
    let samples = (0..<48_000).map { Float(0.1 * sin(2 * Double.pi * 1_000 * Double($0) / 48_000)) }
    let level = NoiseLevelCalculator.levelDbfs(samples)
    #expect(abs(level - 20 * log10(0.1 / 2.0.squareRoot())) < 0.1)
  }

  @Test("帯域ごとのレベルは信号のある帯域だけ高くなる")
  func bandLevels() throws {
    let samples = (0..<48_000).map { Float(0.1 * sin(2 * Double.pi * 1_000 * Double($0) / 48_000)) }
    let levels = try NoiseLevelCalculator.levels(
      of: samples, sampleRateHz: 48_000, bands: BandParameters())
    let thousand = try #require(levels.bandDbfs[OctaveBand(centerFrequencyHz: 1_000)])
    let twoFifty = try #require(levels.bandDbfs[OctaveBand(centerFrequencyHz: 250)])
    #expect(thousand > twoFifty + 30)
    #expect(abs(thousand - levels.overallDbfs) < 1.0)
  }
}
