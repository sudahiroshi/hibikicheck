import Foundation
import Testing

@testable import AcousticsCore

/// spec 4.2 の初期値がそのまま既定値になっていることを確認する。
@Suite("パラメータの既定値")
struct MeasurementParameterDefaultsTests {
  @Test("ESS の初期値が spec 4.2 と一致する")
  func signalDefaults() {
    let signal = SignalParameters.default
    #expect(signal.startFrequencyHz == 150)
    #expect(signal.endFrequencyHz == 16_000)
    #expect(signal.sweepDurationS == 4.0)
    #expect(signal.repeatCount == 3)
    #expect(signal.gapS == 3.0)
    #expect(signal.prerollS == 1.0)
    #expect(signal.fadeMs == 10)
    #expect(signal.amplitudeDbfs == -1.0)
    #expect(signal.sampleRateHz == 48_000)
    #expect(signal.bitDepth == 24)
  }

  @Test("1テイクの再生系列は約 22 秒になる（spec 4.2）")
  func sequenceDuration() {
    #expect(SignalParameters.default.sequenceDurationS == 22.0)
  }

  @Test("帯域と品質チェックの初期値が spec 5.3、5.5 と一致する")
  func analysisDefaults() {
    let parameters = MeasurementParameters.default
    #expect(parameters.analysis.bands.centerFrequenciesHz == [125, 250, 500, 1000, 2000, 4000])
    #expect(parameters.analysis.bands.filterOrder == 6)
    #expect(parameters.analysis.decay.t20RangeDb == -25...(-5))
    #expect(parameters.analysis.decay.t30RangeDb == -35...(-5))
    #expect(parameters.analysis.decay.edtRangeDb == -10...0)
    #expect(parameters.analysis.directSoundRemoval.singleDevicePlacedMs == 2.0)
    #expect(parameters.analysis.directSoundRemoval.singleDeviceHandheldMs == 4.0)
    #expect(parameters.qualityCheck.decayRangeDb == 35)
    #expect(parameters.qualityCheck.coefficientOfVariationLimitPct == 10)
    #expect(parameters.qualityCheck.impulsiveNoiseDb == 6)
  }
}

/// 設定 JSON による上書き（spec 9.1）。
@Suite("パラメータの読み込み")
struct MeasurementParameterDecodingTests {
  private func decode(_ json: String) throws -> MeasurementParameters {
    try JSONDecoder().decode(MeasurementParameters.self, from: Data(json.utf8))
  }

  @Test("空の JSON ではすべて既定値になる")
  func emptyObjectKeepsDefaults() throws {
    #expect(try decode("{}") == .default)
  }

  @Test("指定した項目だけが上書きされ、ほかは既定値のまま残る")
  func partialOverride() throws {
    let parameters = try decode(
      """
      { "ess": { "f1_hz": 100 }, "qc": { "decay_range_db": 30 } }
      """)
    #expect(parameters.signal.startFrequencyHz == 100)
    #expect(parameters.signal.endFrequencyHz == SignalParameters.default.endFrequencyHz)
    #expect(parameters.qualityCheck.decayRangeDb == 30)
    #expect(
      parameters.qualityCheck.impulsiveNoiseDb == QualityCheckParameters.default.impulsiveNoiseDb)
    #expect(parameters.analysis == .default)
  }

  @Test("減衰区間は [下限, 上限] の配列で指定できる")
  func decayRangeOverride() throws {
    let parameters = try decode(
      """
      { "analysis": { "decay": { "t20_range_db": [-30, -10] } } }
      """)
    #expect(parameters.analysis.decay.t20RangeDb == -30...(-10))
    #expect(parameters.analysis.decay.t30RangeDb == DecayParameters().t30RangeDb)
  }

  @Test("減衰区間の要素数が 2 でなければ読み込みに失敗する")
  func decayRangeRejectsMalformedArray() throws {
    #expect(throws: DecodingError.self) {
      try decode(
        """
        { "analysis": { "decay": { "t20_range_db": [-30] } } }
        """)
    }
  }

  @Test("符号化した結果を読み戻すと元に戻る")
  func roundTrip() throws {
    var parameters = MeasurementParameters.default
    parameters.signal.amplitudeDbfs = -7.0
    parameters.analysis.decay.edtRangeDb = -12...0
    let data = try JSONEncoder().encode(parameters)
    #expect(try JSONDecoder().decode(MeasurementParameters.self, from: data) == parameters)
  }
}
