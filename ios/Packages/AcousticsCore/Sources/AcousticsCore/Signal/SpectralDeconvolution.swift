import Foundation

/// 検証用の逆畳み込み（方法 2、spec 5.1.2）。
///
/// 正則化付きの周波数領域除算で、録音から直接インパルス応答を求める。
/// ```
/// H(f) = Y(f) X*(f) / ( |X(f)|² + ε(f) )
/// ```
/// ε(f) は Kirkeby の正則化。スイープの帯域 [f1, f2] 内では小さく、帯域外では大きくし、
/// 境界は 1/6 オクターブ幅で滑らかにつなぐ。
///
/// **用途は方法 1（`LinearConvolution` による Farina 法）との比較のみ**で、
/// 品質チェックや結果表示には使わない（spec 5.1.2、15.5）。
/// 検証の独立性のため、方法 1 とは FFT と「ゼロ詰め長の規則」以外を共有しない（spec 16.1）。
public enum SpectralDeconvolution {
  /// 録音と再生系列からインパルス応答を求める。
  ///
  /// 戻り値の時刻の基準は方法 1 の出力とそろえてある（スイープ長 − 1 サンプルの遅れを含む）。
  /// 同じ切り出し位置をそのまま使えるようにするため（spec 15.3 の `ir_spectral.wav`）。
  ///
  /// - Parameters:
  ///   - recording: 録音した信号。
  ///   - sweep: 再生した1スイープ分の信号（`ExcitationSignal.sweep`）。
  ///   - signal: 帯域 [f1, f2] とサンプリング周波数を読むためのパラメータ。
  ///   - regularization: 正則化のパラメータ。
  public static func deconvolve(
    recording: [Float],
    sweep: [Float],
    signal: SignalParameters,
    regularization: RegularizationParameters
  ) throws -> [Float] {
    guard !recording.isEmpty, !sweep.isEmpty else {
      throw AcousticsError.insufficientData(
        required: 1, actual: min(recording.count, sweep.count))
    }
    let fftLength = RealFourierTransform.lengthForLinearConvolution(
      recording.count, sweep.count)
    let transform = try RealFourierTransform(length: fftLength)

    let excitationSpectrum = transform.forward(sweep)
    let recordingSpectrum = transform.forward(recording)
    let power = excitationSpectrum.powerSpectrum
    let epsilon = try regularizationProfile(
      power: power, spectrum: excitationSpectrum, signal: signal,
      regularization: regularization)

    var quotient = recordingSpectrum
    for bin in 0..<excitationSpectrum.binCount {
      let denominator = Double(power[bin]) + epsilon[bin]
      guard denominator > 0 else {
        quotient.real[bin] = 0
        quotient.imaginary[bin] = 0
        continue
      }
      // Y(f) X*(f)
      let numeratorReal =
        Double(recordingSpectrum.real[bin]) * Double(excitationSpectrum.real[bin])
        + Double(recordingSpectrum.imaginary[bin]) * Double(excitationSpectrum.imaginary[bin])
      let numeratorImaginary =
        Double(recordingSpectrum.imaginary[bin]) * Double(excitationSpectrum.real[bin])
        - Double(recordingSpectrum.real[bin]) * Double(excitationSpectrum.imaginary[bin])
      quotient.real[bin] = Float(numeratorReal / denominator)
      quotient.imaginary[bin] = Float(numeratorImaginary / denominator)
    }
    quotient.imaginary[0] = 0
    quotient.imaginary[quotient.binCount - 1] = 0

    let impulseResponse = transform.inverse(quotient)

    // 方法 1 は逆フィルタとの畳み込みでスイープ長 − 1 サンプル遅れるため、そろえる。
    let delay = sweep.count - 1
    var aligned = [Float](repeating: 0, count: recording.count + sweep.count - 1)
    for index in 0..<min(recording.count, impulseResponse.count) {
      let position = index + delay
      guard position < aligned.count else { break }
      aligned[position] = impulseResponse[index]
    }
    return aligned
  }

  /// 周波数ごとの ε(f) を作る（spec 5.1.2）。
  ///
  /// 帯域内では `|X(f)|²` の帯域内最大値の `inBandEpsilonRatio` 倍、帯域外では
  /// `outOfBandEpsilonRatio` 倍。境界は指定した幅（オクターブ）で対数的に補間する。
  static func regularizationProfile(
    power: [Float],
    spectrum: RealSpectrum,
    signal: SignalParameters,
    regularization: RegularizationParameters
  ) throws -> [Double] {
    let sampleRate = signal.sampleRateHz
    var inBandMaximum = 0.0
    for bin in 0..<spectrum.binCount {
      let frequency = spectrum.frequencyHz(bin: bin, sampleRateHz: sampleRate)
      if frequency >= signal.startFrequencyHz && frequency <= signal.endFrequencyHz {
        inBandMaximum = max(inBandMaximum, Double(power[bin]))
      }
    }
    guard inBandMaximum > 0 else {
      throw AcousticsError.insufficientData(required: 1, actual: 0)
    }

    let inBandEpsilon = max(
      regularization.inBandEpsilonRatio * inBandMaximum, Double.leastNormalMagnitude)
    let outOfBandEpsilon = max(
      regularization.outOfBandEpsilonRatio * inBandMaximum, Double.leastNormalMagnitude)
    let logIn = log(inBandEpsilon)
    let logOut = log(outOfBandEpsilon)

    return (0..<spectrum.binCount).map { bin in
      let frequency = spectrum.frequencyHz(bin: bin, sampleRateHz: sampleRate)
      let weight = inBandWeight(
        frequencyHz: frequency, signal: signal,
        transitionOctaves: regularization.transitionOctaves)
      return exp(logOut + weight * (logIn - logOut))
    }
  }

  /// 帯域内らしさ（1 = 完全に帯域内、0 = 完全に帯域外）。
  ///
  /// 境界をまたぐ `transitionOctaves` の幅で、レイズドコサインで滑らかにつなぐ。
  private static func inBandWeight(
    frequencyHz: Double, signal: SignalParameters, transitionOctaves: Double
  ) -> Double {
    guard frequencyHz > 0 else { return 0 }
    guard transitionOctaves > 0 else {
      return (frequencyHz >= signal.startFrequencyHz && frequencyHz <= signal.endFrequencyHz)
        ? 1 : 0
    }
    let lower = log2(frequencyHz / signal.startFrequencyHz) / transitionOctaves + 0.5
    let upper = 0.5 - log2(frequencyHz / signal.endFrequencyHz) / transitionOctaves
    return min(raisedCosine(lower), raisedCosine(upper))
  }

  private static func raisedCosine(_ position: Double) -> Double {
    let clamped = min(max(position, 0), 1)
    return 0.5 * (1 - cos(Double.pi * clamped))
  }
}
