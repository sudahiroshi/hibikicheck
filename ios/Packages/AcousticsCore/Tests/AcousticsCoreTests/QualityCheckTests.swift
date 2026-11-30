import Foundation
import Testing

@testable import AcousticsCore

/// 品質チェックの各判定（spec 5.5、13.1）。
@Suite("品質チェック")
struct QualityCheckTests {
  private static let truth: [Double: Double] = [250: 0.70, 1000: 0.55, 4000: 0.35]

  /// 3 本のスイープを含むテイクを合成して解析する。
  ///
  /// 録音は実機と同じように、まずピークが 0.3 になるよう正規化してから暗騒音を足す。
  /// 正規化しないと合成の振幅がそのまま残り、常に音割れと判定されてしまう。
  private func analyze(
    noiseLevelDbfs: Double = -80,
    clips: Bool = false,
    burstOnSweep: Int? = nil
  ) throws -> (analysis: TakeAnalysis, recording: [Float]) {
    var parameters = MeasurementParameters.default
    parameters.signal = SyntheticMeasurement.signalParameters(repeats: 3)
    parameters.analysis = SyntheticMeasurement.analysisParameters()
    let excitation = try ExcitationSignal(parameters: parameters.signal)

    var room = SyntheticRoom(reverberationTimes: Self.truth, durationS: 2.0)
    room.content = .tone
    var recording = try room.recording(of: excitation.sequence())

    let peak = recording.reduce(Float(0)) { max($0, abs($1)) }
    if peak > 0 {
      let scale = Float(0.3) / peak
      for index in 0..<recording.count { recording[index] *= scale }
    }
    var generator = SplitMix64(seed: 99)
    let noiseAmplitude = pow(10.0, noiseLevelDbfs / 20.0)
    for index in 0..<recording.count {
      recording[index] += Float(generator.nextGaussian() * noiseAmplitude)
    }

    if clips {
      for index in 0..<200 { recording[recording.count / 2 + index] = 1.0 }
    }
    if let burstOnSweep {
      // 指定したスイープの最中に突発的な雑音（物音）を入れる。
      //
      // 逆フィルタをかけると、録音時刻 t の衝撃音はスイープ長ぶん後ろへ広がる。
      // 切り出したインパルス応答の後半（ピークから 1 s 以降）に届かせるため、
      // スイープが始まってしばらくした時刻に置く。
      let sampleRate = parameters.signal.sampleRateHz
      let period = (parameters.signal.sweepDurationS + parameters.signal.gapS) * sampleRate
      let start = Int(
        parameters.signal.prerollS * sampleRate + Double(burstOnSweep) * period
          + 2.0 * sampleRate)
      for index in 0..<400 where start + index < recording.count {
        recording[start + index] += 0.05
      }
    }

    let analysis = try TakeAnalyzer.analyze(
      recording: recording, excitation: excitation, mode: .dual, mounting: .tripod,
      parameters: parameters)
    return (analysis, recording)
  }
  @Test("正常なテイクは合格になる")
  func cleanTakePasses() throws {
    let (analysis, _) = try analyze()
    #expect(analysis.quality.verdict == .pass, "判定 \(analysis.quality)")
    #expect(analysis.quality.clipping == false)
    #expect(analysis.quality.insufficientDecayBands.isEmpty)
    #expect(analysis.perSweepT20.count == 3)
  }

  @Test("音割れがあると不合格になる（spec 5.5）")
  func clippingFails() throws {
    let (analysis, _) = try analyze(clips: true)
    #expect(analysis.quality.clipping)
    #expect(analysis.quality.verdict == .fail)
  }

  @Test("減衰レンジが足りないと不合格になる（spec 5.5）")
  func insufficientDecayRangeFails() throws {
    let (analysis, _) = try analyze(noiseLevelDbfs: -25)
    #expect(
      !analysis.quality.insufficientDecayBands.isEmpty, "使える幅 \(analysis.quality.decayRangeDb)")
    #expect(analysis.quality.verdict == .fail)
  }

  @Test("3 本のばらつきが大きいと注意になる（spec 5.5）")
  func excessiveVariationWarns() throws {
    let band = OctaveBand(centerFrequencyHz: 1000)
    let set = ImpulseResponseSet(
      sampleRateHz: 48_000, responses: Array(repeating: [Float](repeating: 0, count: 10), count: 3),
      average: [Float](repeating: 0, count: 10), extractionStarts: [0, 0, 0], peakOffset: 0,
      alignmentShifts: [0, 0, 0])
    let bands = [
      BandAnalysis(
        band: band, isExcited: true,
        decayCurve: DecayCurve(
          levelsDb: [0, -40], sampleRateHz: 48_000, truncationIndex: 2, noiseLevelDb: -60,
          converged: true),
        reverberationTimes: [:], filteredResponse: [], filteredResponseAfterRemoval: [],
        integrationStartIndex: 0)
    ]
    let result = QualityChecker.check(
      recording: [0, 0, 0], bands: bands,
      perSweepT20: [[band: 0.50], [band: 0.62], [band: 0.72]],
      impulseResponses: set, parameters: .default)

    #expect(result.excessiveVariationBands == [band])
    #expect(result.verdict == .warn)
    #expect((result.coefficientOfVariationPct[band] ?? 0) > 10)
  }

  @Test("変動係数の計算")
  func coefficientOfVariation() {
    #expect(QualityChecker.coefficientOfVariationPct([1.0, 1.0, 1.0]) == 0)
    let value = QualityChecker.coefficientOfVariationPct([0.9, 1.0, 1.1]) ?? 0
    #expect(abs(value - 10) < 0.01)
    #expect(QualityChecker.coefficientOfVariationPct([1.0]) == nil)
  }

  @Test("突発雑音があると注意になる（spec 5.5）")
  func impulsiveNoiseWarns() throws {
    let (analysis, _) = try analyze(burstOnSweep: 1)
    #expect(analysis.quality.impulsiveNoise, "判定 \(analysis.quality)")
    #expect(analysis.quality.impulsiveNoiseSweepIndex == 1)
    #expect(analysis.quality.verdict == .warn)
  }

  @Test("突発雑音の判定は 1 本だけ大きいときに反応する")
  func impulsiveNoiseDetection() {
    let sampleRate = 48_000.0
    func response(tailAmplitude: Float) -> [Float] {
      var samples = [Float](repeating: 0, count: Int(2 * sampleRate))
      for index in Int(1.5 * sampleRate)..<samples.count { samples[index] = tailAmplitude }
      return samples
    }
    let noisy = ImpulseResponseSet(
      sampleRateHz: sampleRate,
      responses: [
        response(tailAmplitude: 0.01), response(tailAmplitude: 0.1), response(tailAmplitude: 0.01),
      ],
      average: [], extractionStarts: [0, 0, 0], peakOffset: 0, alignmentShifts: [0, 0, 0])
    #expect(QualityChecker.impulsiveNoiseSweep(in: noisy, parameters: .default) == 1)

    let even = ImpulseResponseSet(
      sampleRateHz: sampleRate,
      responses: Array(repeating: response(tailAmplitude: 0.01), count: 3),
      average: [], extractionStarts: [0, 0, 0], peakOffset: 0, alignmentShifts: [0, 0, 0])
    #expect(QualityChecker.impulsiveNoiseSweep(in: even, parameters: .default) == nil)
  }
}
