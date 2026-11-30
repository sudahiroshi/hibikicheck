import Foundation

/// 指数スイープ（ESS）と、その逆フィルタ・再生系列（spec 4.2）。
///
/// 生成式（`L = T / ln(f2 / f1)`）：
/// ```
/// x(t) = sin( 2π f1 L (exp(t/L) − 1) ),  0 ≤ t < T
/// ```
/// 逆フィルタは `x(t)` を時間反転し、振幅包絡 `exp(−t'/L)`（t' は反転前の時刻）を
/// かけたもの。`x * x_inv` のピークが 1 になるよう正規化してあるので、
/// 逆畳み込みで得られるインパルス応答は再生の振幅によらない。
///
/// 参考：A. Farina, "Simultaneous measurement of impulse response and distortion
/// with a swept-sine technique", AES 108th Convention (2000).
public struct ExcitationSignal: Sendable {
  /// 生成に使ったパラメータ。
  public let parameters: SignalParameters
  /// 1スイープ分の信号（フェードとデジタル振幅を含む。実際に再生する波形）。
  public let sweep: [Float]
  /// 逆フィルタ（1スイープ分、正規化済み）。
  public let inverseFilter: [Float]

  /// パラメータから生成する。
  public init(parameters: SignalParameters) throws {
    try Self.validate(parameters)
    self.parameters = parameters

    let sampleRate = parameters.sampleRateHz
    let sweepCount = Int((parameters.sweepDurationS * sampleRate).rounded())
    let decayTimeConstant = Self.decayTimeConstant(parameters)
    let amplitude = pow(10.0, parameters.amplitudeDbfs / 20.0)

    var sweep = [Float](repeating: 0, count: sweepCount)
    for index in 0..<sweepCount {
      let time = Double(index) / sampleRate
      let phase =
        2 * Double.pi * parameters.startFrequencyHz * decayTimeConstant
        * (exp(time / decayTimeConstant) - 1)
      sweep[index] = Float(amplitude * sin(phase))
    }
    Self.applyFades(&sweep, fadeMs: parameters.fadeMs, sampleRateHz: sampleRate)
    self.sweep = sweep

    // 時間反転 ＋ 振幅包絡。
    //
    // ESS はスイープが低い周波数に長くとどまるため、振幅スペクトルが f^(-1/2) に比例する。
    // 平坦なインパルスを得るには逆フィルタの振幅を f^(+1/2) に比例させる必要があり、
    // 反転後の信号では高い周波数が先頭に来るので、包絡は先頭を 1、末尾を f1/f2 にする
    // 減衰（時定数 L）になる。
    var inverse = [Float](repeating: 0, count: sweepCount)
    for index in 0..<sweepCount {
      let reversedTime = Double(index) / sampleRate
      inverse[index] = Float(
        Double(sweep[sweepCount - 1 - index]) * exp(-reversedTime / decayTimeConstant))
    }
    // `x * x_inv` のピークが 1 になるよう正規化する。
    let response = try LinearConvolution.convolve(sweep, inverse)
    let peak = response.reduce(0) { max($0, abs($1)) }
    guard peak > 0 else {
      throw AcousticsError.invalidParameter(name: "sweep", reason: "スイープの振幅が 0")
    }
    self.inverseFilter = inverse.map { $0 / peak }
  }

  /// 1テイクの再生系列を作る（spec 4.2）。
  ///
  /// プリロール → [スイープ ＋ 無音] × 繰り返し回数。
  ///
  /// - Parameter includesPreroll: 2台モードの再生側はプリロールを鳴らさないため `false` にする（spec 4.9）。
  public func sequence(includesPreroll: Bool = true) -> [Float] {
    let sampleRate = parameters.sampleRateHz
    let prerollCount = includesPreroll ? Int((parameters.prerollS * sampleRate).rounded()) : 0
    let gapCount = Int((parameters.gapS * sampleRate).rounded())
    let period = sweep.count + gapCount

    var sequence = [Float](repeating: 0, count: prerollCount + period * parameters.repeatCount)
    for repeatIndex in 0..<parameters.repeatCount {
      let start = prerollCount + repeatIndex * period
      for index in 0..<sweep.count {
        sequence[start + index] = sweep[index]
      }
    }
    return sequence
  }

  /// 再生系列の中で各スイープが始まるサンプル位置（spec 5.1.3 の1台モードの切り出しに使う）。
  public func sweepStartIndices(includesPreroll: Bool = true) -> [Int] {
    let sampleRate = parameters.sampleRateHz
    let prerollCount = includesPreroll ? Int((parameters.prerollS * sampleRate).rounded()) : 0
    let period = sweep.count + Int((parameters.gapS * sampleRate).rounded())
    return (0..<parameters.repeatCount).map { prerollCount + $0 * period }
  }

  /// `L = T / ln(f2 / f1)`。スイープが 1 オクターブ上がるのにかかる時間を決める定数。
  static func decayTimeConstant(_ parameters: SignalParameters) -> Double {
    parameters.sweepDurationS / log(parameters.endFrequencyHz / parameters.startFrequencyHz)
  }

  /// 開始・終了にハーフハン窓をかける（spec 4.2）。
  private static func applyFades(_ signal: inout [Float], fadeMs: Double, sampleRateHz: Double) {
    let fadeCount = min(Int((fadeMs / 1000 * sampleRateHz).rounded()), signal.count / 2)
    guard fadeCount > 0 else { return }
    for index in 0..<fadeCount {
      let phase = Double(index) / Double(fadeCount)
      let window = Float(0.5 * (1 - cos(Double.pi * phase)))
      signal[index] *= window
      signal[signal.count - 1 - index] *= window
    }
  }

  private static func validate(_ parameters: SignalParameters) throws {
    guard parameters.sampleRateHz > 0 else {
      throw AcousticsError.invalidParameter(name: "sampleRateHz", reason: "正の値にする")
    }
    guard parameters.startFrequencyHz > 0 else {
      throw AcousticsError.invalidParameter(name: "f1_hz", reason: "正の値にする")
    }
    guard parameters.endFrequencyHz > parameters.startFrequencyHz else {
      throw AcousticsError.invalidParameter(name: "f2_hz", reason: "f1 より大きくする")
    }
    guard parameters.endFrequencyHz <= parameters.sampleRateHz / 2 else {
      throw AcousticsError.invalidParameter(
        name: "f2_hz", reason: "ナイキスト周波数（\(parameters.sampleRateHz / 2) Hz）以下にする")
    }
    guard parameters.sweepDurationS > 0 else {
      throw AcousticsError.invalidParameter(name: "sweep_s", reason: "正の値にする")
    }
    guard parameters.repeatCount >= 1 else {
      throw AcousticsError.invalidParameter(name: "repeats", reason: "1 以上にする")
    }
    guard parameters.gapS >= 0, parameters.prerollS >= 0 else {
      throw AcousticsError.invalidParameter(name: "gap_s / preroll_s", reason: "0 以上にする")
    }
  }
}
