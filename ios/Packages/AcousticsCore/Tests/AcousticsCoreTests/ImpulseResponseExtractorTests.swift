import Foundation
import Testing

@testable import AcousticsCore

/// インパルス応答の切り出しと平均（spec 5.1.3）。
@Suite("インパルス応答の切り出し")
struct ImpulseResponseExtractorTests {
  private func parameters() -> SignalParameters {
    var parameters = SignalParameters.default
    parameters.sweepDurationS = 0.5
    parameters.gapS = 0.3
    parameters.prerollS = 0.2
    return parameters
  }

  private func extraction() -> ImpulseResponseExtraction {
    ImpulseResponseExtraction(prePeakS: 0.01, postPeakS: 0.1)
  }

  /// 指定した位置に 1 を持つインパルス応答。
  private func delta(at index: Int, count: Int) -> [Float] {
    var response = [Float](repeating: 0, count: count)
    response[index] = 1
    return response
  }

  @Test("1台モードでは予定のスケジュールどおりに切り出す")
  func singleModeUsesSchedule() throws {
    let excitation = try ExcitationSignal(parameters: parameters())
    let delayed = delta(at: 100, count: 2_000)
    let recording = try LinearConvolution.convolve(excitation.sequence(), delayed)
    let deconvolved = try LinearConvolution.convolve(recording, excitation.inverseFilter)

    let set = try ImpulseResponseExtractor.extract(
      deconvolved: deconvolved, excitation: excitation, mode: .single, extraction: extraction())

    #expect(set.responses.count == 3)
    #expect(set.peakOffset == Int(0.01 * 48_000))
    for response in set.responses {
      let peak = ImpulseResponseExtractor.peakIndex(in: response, from: 0, to: response.count)
      #expect(peak == set.peakOffset)
    }
    // 3本が同じなので平均も同じ形になる。
    #expect(abs(set.average[set.peakOffset] - 1) < 0.01)
  }

  @Test("端末の再生・録音の遅れがあっても最初のピークから追従する（spec 5.1.3）")
  func singleModeFollowsUnknownLatency() throws {
    let excitation = try ExcitationSignal(parameters: parameters())
    let latency = 1_234
    var recording = try LinearConvolution.convolve(
      excitation.sequence(), delta(at: 100, count: 2_000))
    recording = [Float](repeating: 0, count: latency) + recording
    let deconvolved = try LinearConvolution.convolve(recording, excitation.inverseFilter)

    let set = try ImpulseResponseExtractor.extract(
      deconvolved: deconvolved, excitation: excitation, mode: .single, extraction: extraction())
    for response in set.responses {
      #expect(
        ImpulseResponseExtractor.peakIndex(in: response, from: 0, to: response.count)
          == set.peakOffset)
    }
  }

  @Test("2台モードではスイープごとのずれを検出して合わせる（spec 5.1.3）")
  func dualModeAlignsEachSweep() throws {
    let signal = parameters()
    let excitation = try ExcitationSignal(parameters: signal)
    let sampleRate = signal.sampleRateHz

    // スイープごとに異なるずれを入れた録音を作る（2台のクロックのずれを模す）。
    let jitters = [0, 37, -52]
    let period = Int((signal.sweepDurationS + signal.gapS) * sampleRate)
    let prerollCount = Int(signal.prerollS * sampleRate)
    var played = [Float](repeating: 0, count: prerollCount + period * 3 + 2_000)
    for (index, jitter) in jitters.enumerated() {
      let start = prerollCount + index * period + jitter
      for offset in 0..<excitation.sweep.count {
        played[start + offset] += excitation.sweep[offset]
      }
    }
    let recording = try LinearConvolution.convolve(played, delta(at: 100, count: 500))
    let deconvolved = try LinearConvolution.convolve(recording, excitation.inverseFilter)

    let set = try ImpulseResponseExtractor.extract(
      deconvolved: deconvolved, excitation: excitation, mode: .dual, extraction: extraction())
    for response in set.responses {
      #expect(
        ImpulseResponseExtractor.peakIndex(in: response, from: 0, to: response.count)
          == set.peakOffset)
    }
    #expect(abs(set.average[set.peakOffset] - 1) < 0.01)
  }

  @Test("相互相関のずらし量を正しく求める")
  func alignmentShiftIsFound() {
    var reference = [Float](repeating: 0, count: 200)
    reference[50] = 1
    reference[55] = 0.5
    var target = [Float](repeating: 0, count: 200)
    target[57] = 1
    target[62] = 0.5

    let shift = ImpulseResponseExtractor.bestAlignmentShift(
      reference: reference, target: target, window: 200, maximumShift: 20)
    #expect(shift == 7)
  }

  @Test("方法 1 と方法 2 で切り出し位置がそろう（spec 15.3）")
  func bothMethodsShareTimeOrigin() throws {
    let signal = parameters()
    let excitation = try ExcitationSignal(parameters: signal)
    let recording = try LinearConvolution.convolve(
      excitation.sequence(), delta(at: 100, count: 2_000))

    let method1 = try LinearConvolution.convolve(recording, excitation.inverseFilter)
    let method2 = try SpectralDeconvolution.deconvolve(
      recording: recording, sweep: excitation.sweep, signal: signal,
      regularization: .init())

    let set1 = try ImpulseResponseExtractor.extract(
      deconvolved: method1, excitation: excitation, mode: .single, extraction: extraction())
    let set2 = try ImpulseResponseExtractor.extract(
      deconvolved: method2, excitation: excitation, mode: .single, extraction: extraction())

    #expect(set1.extractionStarts == set2.extractionStarts)
    #expect(set1.peakOffset == set2.peakOffset)
    // 実効的な帯域の形が違うため振幅は一致しないが、ピークの位置はそろう。
    // 値そのものの比較（T20 の差）は方法比較のテストで行う（spec 15.5）。
    for set in [set1, set2] {
      #expect(
        ImpulseResponseExtractor.peakIndex(in: set.average, from: 0, to: set.average.count)
          == set.peakOffset)
    }
  }

  @Test("4 チャンネル信号はスイープ 3 本と平均になる（spec 7.2）")
  func multichannelLayout() throws {
    let excitation = try ExcitationSignal(parameters: parameters())
    let recording = try LinearConvolution.convolve(
      excitation.sequence(), delta(at: 100, count: 2_000))
    let deconvolved = try LinearConvolution.convolve(recording, excitation.inverseFilter)
    let set = try ImpulseResponseExtractor.extract(
      deconvolved: deconvolved, excitation: excitation, mode: .single, extraction: extraction())

    let signal = set.multichannelSignal
    #expect(signal.channelCount == 4)
    #expect(signal.channels[3] == set.average)
  }
}

/// 直接音の除去（spec 5.2）。
@Suite("直接音の除去")
struct DirectSoundRemoverTests {
  @Test("モードと設置方法で時間窓が決まる（spec 5.2）")
  func windowDependsOnModeAndMounting() {
    let parameters = DirectSoundRemoval()
    #expect(
      DirectSoundRemover.windowMs(mode: .single, mounting: .tripod, parameters: parameters) == 2.0)
    #expect(
      DirectSoundRemover.windowMs(mode: .single, mounting: .furniture, parameters: parameters)
        == 2.0)
    #expect(
      DirectSoundRemover.windowMs(mode: .single, mounting: .handheld, parameters: parameters)
        == 4.0)
    #expect(
      DirectSoundRemover.windowMs(mode: .dual, mounting: .handheld, parameters: parameters) == nil)
  }

  @Test("先頭からピーク + 指定した長さまでがゼロになる（spec 5.2）")
  func zeroesUpToTheEndOfTheWindow() {
    let response = [Float](repeating: 1, count: 1_000)
    let result = DirectSoundRemover.remove(
      from: response, peakIndex: 100, windowMs: 2.0, sampleRateHz: 48_000)
    // 時間反転フィルタリングで直接音がピークより前へ広がるため、ピーク以前も消す。
    #expect(result[0] == 0)
    #expect(result[99] == 0)
    #expect(result[100] == 0)
    #expect(result[195] == 0)
    #expect(result[196] == 1)
  }
}
