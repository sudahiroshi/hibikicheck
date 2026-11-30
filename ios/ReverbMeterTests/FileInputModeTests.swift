import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// ファイル入力モード（spec 15.4）と、そこから結果が出るまでの一連の処理。
@Suite("ファイル入力モード")
struct FileInputModeTests {
  private static let truth: [Double: Double] = [250: 0.70, 1000: 0.55, 4000: 0.35]

  /// 合成録音を WAV に書き出し、その場所を返す。
  private func makeWaveFile() throws -> (url: URL, parameters: MeasurementParameters) {
    let parameters = SyntheticRecording.parameters()
    let synthetic = try SyntheticRecording.make(
      parameters: parameters, reverberationTimes: Self.truth)
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("synthetic-\(UUID().uuidString).wav")
    try WaveFile.write(
      MultichannelSignal(mono: synthetic.recording, sampleRateHz: parameters.signal.sampleRateHz),
      format: .int24, to: url)
    return (url, parameters)
  }

  @Test("WAV を読み込んで、真値に近い T20 が得られる（spec 15.4、plan 段階 2 の完了条件）")
  func analyzesWaveFile() async throws {
    let (url, parameters) = try makeWaveFile()
    defer { try? FileManager.default.removeItem(at: url) }

    let audioIO = try FileAudioIO(contentsOf: url)
    #expect(audioIO.fileName == url.lastPathComponent)

    let runner = TakeRunner(
      parameters: parameters,
      analysisOptions: TakeAnalysisOptions(retainsVerificationData: true))
    let record = try await runner.run(audioIO: audioIO, mode: .dual, mounting: .tripod)

    #expect(record.device.inputDataSource == "ファイル入力")
    #expect(record.analysis.quality.clipping == false)

    for band in record.analysis.bands where band.isExcited {
      guard let trueValue = Self.truth[band.band.centerFrequencyHz] else { continue }
      let measured = try #require(band.value(of: .t20))
      let errorPct = (measured - trueValue) / trueValue * 100
      #expect(abs(errorPct) <= 3, "\(band.band.key) Hz の誤差 \(errorPct)%")
    }

    // 125 Hz 帯は励振帯域外なので値を出さない（spec 5.3）。
    let invalid = record.analysis.bands.filter { !$0.isExcited }.map(\.band.key)
    #expect(invalid == ["125"])
  }

  @Test("方法 1 と方法 2 の比較が出る（spec 15.5）")
  func methodComparisonIsAvailable() async throws {
    let (url, parameters) = try makeWaveFile()
    defer { try? FileManager.default.removeItem(at: url) }

    let runner = TakeRunner(
      parameters: parameters,
      analysisOptions: TakeAnalysisOptions(retainsVerificationData: true))
    let record = try await runner.run(
      audioIO: try FileAudioIO(contentsOf: url), mode: .dual, mounting: .tripod)

    let comparison = try #require(record.analysis.verification?.methodComparison)
    #expect(!comparison.exceedsTolerance)
    for (band, byMetric) in comparison.differencePct {
      if let difference = byMetric[.t20] {
        #expect(abs(difference) <= 2, "\(band.key) Hz の差 \(difference)%")
      }
    }
  }

  @Test("空のファイルは読み込めない")
  func rejectsEmptySignal() async {
    let audioIO = FileAudioIO(
      signal: MultichannelSignal(mono: [], sampleRateHz: 48_000), fileName: "empty.wav")
    await #expect(throws: AudioIOError.self) { try await audioIO.prepare() }
  }
}
