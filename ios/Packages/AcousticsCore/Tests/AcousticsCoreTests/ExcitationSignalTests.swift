import Foundation
import Testing

@testable import AcousticsCore

/// ESS と逆フィルタ（spec 4.2、13.1）。
@Suite("励振信号")
struct ExcitationSignalTests {
  /// テストを短く保つため、本番より短いスイープを使う設定。
  private func shortParameters() -> SignalParameters {
    var parameters = SignalParameters.default
    parameters.sweepDurationS = 1.0
    parameters.gapS = 0.5
    parameters.prerollS = 0.25
    return parameters
  }

  @Test("x * x_inv がインパルスになり、ピーク以外が −60 dB 以下（spec 13.1）")
  func inverseFilterProducesImpulse() throws {
    let parameters = shortParameters()
    let excitation = try ExcitationSignal(parameters: parameters)
    let response = try LinearConvolution.convolve(excitation.sweep, excitation.inverseFilter)

    let peakIndex = excitation.sweep.count - 1
    #expect(abs(response[peakIndex] - 1) < 0.001)

    // 逆畳み込みで得られるのは [f1, f2] に帯域制限されたインパルスなので、
    // ピークの周りには 1/f1 程度の幅の広がりが必ず残る。その外側で評価する。
    let guardSamples = Int(2 / parameters.startFrequencyHz * parameters.sampleRateHz)
    var sidelobe: Float = 0
    for index in 0..<response.count where abs(index - peakIndex) > guardSamples {
      sidelobe = max(sidelobe, abs(response[index]))
    }
    let sidelobeDb = 20 * log10(Double(sidelobe))
    #expect(sidelobeDb < -60, "ピーク以外の最大値 \(sidelobeDb) dB")
  }

  @Test("ピークは正規化されて 1 になり、再生の振幅によらない")
  func peakIsNormalized() throws {
    var quiet = shortParameters()
    quiet.amplitudeDbfs = -20
    let quietResponse = try LinearConvolution.convolve(
      try ExcitationSignal(parameters: quiet).sweep,
      try ExcitationSignal(parameters: quiet).inverseFilter)
    let peak = quietResponse.reduce(0) { max($0, abs($1)) }
    #expect(abs(peak - 1) < 0.01)
  }

  @Test("デジタル振幅が指定どおりになる（spec 4.2）")
  func amplitudeMatchesParameter() throws {
    let parameters = shortParameters()
    let excitation = try ExcitationSignal(parameters: parameters)
    let peak = excitation.sweep.reduce(0) { max($0, abs($1)) }
    let expected = Float(pow(10.0, parameters.amplitudeDbfs / 20.0))
    #expect(abs(peak - expected) < 0.01)
  }

  @Test("掃引の始めは f1、終わりは f2 に近い（spec 4.2）")
  func sweepsFromStartToEndFrequency() throws {
    var parameters = shortParameters()
    parameters.fadeMs = 0  // フェードで零交差が乱れないようにする
    let excitation = try ExcitationSignal(parameters: parameters)
    let sampleRate = parameters.sampleRateHz

    func zeroCrossingFrequency(from start: Int, count: Int) -> Double {
      var crossings = 0
      for index in (start + 1)..<(start + count) {
        let previous = excitation.sweep[index - 1]
        let current = excitation.sweep[index]
        if (previous < 0 && current >= 0) || (previous >= 0 && current < 0) { crossings += 1 }
      }
      return Double(crossings) / 2 / (Double(count) / sampleRate)
    }

    let window = Int(0.02 * sampleRate)
    let startFrequency = zeroCrossingFrequency(from: 0, count: window)
    let endFrequency = zeroCrossingFrequency(
      from: excitation.sweep.count - window - 1, count: window)
    #expect(abs(startFrequency - parameters.startFrequencyHz) / parameters.startFrequencyHz < 0.15)
    #expect(abs(endFrequency - parameters.endFrequencyHz) / parameters.endFrequencyHz < 0.15)
  }

  @Test("再生系列はプリロールとスイープと無音の繰り返しになる（spec 4.2）")
  func sequenceLayout() throws {
    let parameters = shortParameters()
    let excitation = try ExcitationSignal(parameters: parameters)
    let sequence = excitation.sequence()
    let sampleRate = parameters.sampleRateHz

    let expectedCount = Int(parameters.sequenceDurationS * sampleRate)
    #expect(sequence.count == expectedCount)
    #expect(excitation.sweepStartIndices() == [12_000, 84_000, 156_000])
    // プリロールは無音。
    #expect(sequence[0..<12_000].allSatisfy { $0 == 0 })
    // 無音区間も無音。
    #expect(sequence[60_000..<84_000].allSatisfy { $0 == 0 })
  }

  @Test("本番の設定では 22 秒の系列になる（spec 4.2）")
  func defaultSequenceIs22Seconds() throws {
    let excitation = try ExcitationSignal(parameters: .default)
    #expect(excitation.sequence().count == 22 * 48_000)
    #expect(excitation.sequence(includesPreroll: false).count == 21 * 48_000)
  }

  @Test("不正なパラメータは受け付けない")
  func rejectsInvalidParameters() {
    var parameters = SignalParameters.default
    parameters.endFrequencyHz = 100
    #expect(throws: AcousticsError.self) { try ExcitationSignal(parameters: parameters) }

    var tooHigh = SignalParameters.default
    tooHigh.endFrequencyHz = 30_000
    #expect(throws: AcousticsError.self) { try ExcitationSignal(parameters: tooHigh) }
  }
}
