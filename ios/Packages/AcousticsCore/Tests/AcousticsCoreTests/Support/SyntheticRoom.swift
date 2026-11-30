import Foundation

@testable import AcousticsCore

/// 既知の残響時間を持つ合成データを作る（spec 13.1、15.6）。
///
/// 帯域ごとの成分は、白色雑音を周波数領域で帯域に切り出し（矩形の帯域制限）、
/// 指数減衰の包絡をかけて作る。**本番の帯域フィルタ（`OctaveBandFilter`）を使わない**ので、
/// フィルタの誤りが合成データと解析の両方に同じように入ることがない。
struct SyntheticRoom {
  /// サンプリング周波数 [Hz]。
  var sampleRateHz: Double = 48_000
  /// 帯域ごとの真の残響時間 [s]（中心周波数 → T60）。
  var reverberationTimes: [Double: Double]
  /// インパルス応答の長さ [s]。
  var durationS: Double = 2.5
  /// 直接音の振幅（帯域成分の初期振幅 1.0 に対する比）。0 なら直接音を入れない。
  var directSoundAmplitude: Double = 0
  /// 初期反射（遅れ [s] と振幅）。1台モードで端末のすぐ近くの面からの反射を模す。
  var earlyReflectionDelayS: Double = 0
  /// 初期反射の振幅。
  var earlyReflectionAmplitude: Double = 0
  /// 乱数の種（結果を再現できるようにするため）。
  var seed: UInt64 = 20_261_130

  /// 合成インパルス応答。
  func impulseResponse() throws -> [Float] {
    let count = Int(durationS * sampleRateHz)
    var response = [Float](repeating: 0, count: count)

    var bandSeed = seed
    for centerFrequency in reverberationTimes.keys.sorted() {
      guard let reverberationTime = reverberationTimes[centerFrequency] else { continue }
      bandSeed &+= 7919
      let noise = try bandLimitedNoise(
        count: count,
        lowHz: centerFrequency / 2.0.squareRoot(),
        highHz: centerFrequency * 2.0.squareRoot(),
        seed: bandSeed)
      // 振幅は 10^(-3t/T60)（t = T60 で −60 dB）。
      for index in 0..<count {
        let time = Double(index) / sampleRateHz
        let envelope = pow(10.0, -3 * time / reverberationTime)
        response[index] += Float(Double(noise[index]) * envelope)
      }
    }

    if directSoundAmplitude > 0 {
      response[0] += Float(directSoundAmplitude)
    }
    if earlyReflectionAmplitude > 0 {
      let index = Int(earlyReflectionDelayS * sampleRateHz)
      if index < count { response[index] += Float(earlyReflectionAmplitude) }
    }
    return response
  }

  /// 再生系列を合成インパルス応答に通した録音。
  ///
  /// - Parameters:
  ///   - sequence: 再生系列。
  ///   - noiseLevelDbfs: 加える暗騒音の実効値 [dBFS]。`nil` なら加えない。
  ///   - distortion: 2次・3次のひずみ係数。再生系列に加えてから畳み込む（spec 13.1）。
  func recording(
    of sequence: [Float],
    noiseLevelDbfs: Double? = nil,
    distortion: (second: Double, third: Double)? = nil
  ) throws -> [Float] {
    var played = sequence
    if let distortion {
      for index in 0..<played.count {
        let value = Double(played[index])
        played[index] = Float(
          value + distortion.second * value * value + distortion.third * value * value * value)
      }
    }
    var recording = try LinearConvolution.convolve(played, try impulseResponse())
    if let noiseLevelDbfs {
      var generator = SplitMix64(seed: seed &+ 104_729)
      let amplitude = pow(10.0, noiseLevelDbfs / 20.0)
      for index in 0..<recording.count {
        recording[index] += Float(generator.nextGaussian() * amplitude)
      }
    }
    return recording
  }

  /// 周波数領域で帯域を切り出した白色雑音。
  private func bandLimitedNoise(
    count: Int, lowHz: Double, highHz: Double, seed: UInt64
  ) throws -> [Float] {
    var generator = SplitMix64(seed: seed)
    let samples = (0..<count).map { _ in Float(generator.nextGaussian()) }
    let length = RealFourierTransform.lengthAtLeast(count)
    let transform = try RealFourierTransform(length: length)
    var spectrum = transform.forward(samples)
    for bin in 0..<spectrum.binCount {
      let frequency = spectrum.frequencyHz(bin: bin, sampleRateHz: sampleRateHz)
      if frequency < lowHz || frequency > highHz {
        spectrum.real[bin] = 0
        spectrum.imaginary[bin] = 0
      }
    }
    let filtered = transform.inverse(spectrum)
    // 帯域幅によらず初期振幅がそろうように正規化する。
    let peak = filtered.prefix(count).reduce(Float(0)) { max($0, abs($1)) }
    guard peak > 0 else { return [Float](repeating: 0, count: count) }
    return filtered.prefix(count).map { $0 / peak }
  }
}
