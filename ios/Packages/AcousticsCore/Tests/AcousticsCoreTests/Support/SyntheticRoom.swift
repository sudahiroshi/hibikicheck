import Foundation

@testable import AcousticsCore

/// 既知の残響時間を持つ合成データを作る（spec 13.1、15.6）。
///
/// 帯域ごとの成分は、白色雑音を周波数領域で帯域に切り出し（矩形の帯域制限）、
/// 指数減衰の包絡をかけて作る。**本番の帯域フィルタ（`OctaveBandFilter`）を使わない**ので、
/// フィルタの誤りが合成データと解析の両方に同じように入ることがない。
struct SyntheticRoom {
  /// 帯域成分の作り方。
  enum BandContent {
    /// 帯域に切り出した白色雑音（spec 13.1 が想定する作り方）。
    ///
    /// 実際の部屋と同じく、1回分の実現ごとに減衰曲線がゆらぐ。帯域が狭い（中心周波数が
    /// 低い）ほどゆらぎが大きく、1回の測定では T20 が数 % ずれる。
    case noise
    /// 中心周波数の純音。
    ///
    /// 二乗の短時間平均が一定なので、減衰曲線は指数関数そのものになり、ゆらぎ無しで
    /// アルゴリズムの正しさだけを確かめられる。隣の帯域とは 1 オクターブ離れるため
    /// 漏れ込みもほとんど無い。
    case tone
  }

  /// 帯域成分の作り方。
  var content: BandContent = .noise
  /// サンプリング周波数 [Hz]。
  var sampleRateHz: Double = 48_000
  /// 帯域ごとの真の残響時間 [s]（中心周波数 → T60）。
  var reverberationTimes: [Double: Double]
  /// インパルス応答の長さ [s]。
  var durationS: Double = 2.5
  /// 各帯域の成分の幅 [オクターブ]。
  ///
  /// 1.0（帯域いっぱい）では隣り合う成分が接するため、減衰の速さが帯域ごとに違う場合、
  /// 解析フィルタの −3 dB 端から減衰の遅い側が漏れ込んで測定値が偏る。
  /// 帯域ごとに違う残響時間を与えるテストでは、帯域を1つおきに使って離すこと。
  /// 狭めると帯域内のモードが減り、1回分の雑音のばらつきが大きくなるので既定は 1.0 にする。
  var bandWidthOctaves: Double = 1.0
  /// 直接音の振幅（帯域成分の初期振幅 1.0 に対する比）。0 なら直接音を入れない。
  var directSoundAmplitude: Double = 0
  /// 早期減衰の時定数（その帯域の T60 に対する比）。0 なら単一勾配の指数減衰にする。
  ///
  /// 実際の部屋では初期反射が多い前半の減衰が後半より速く、減衰曲線が折れ線になる。
  /// 直接音が支配的なときに回帰区間がこの前半にずれ込むことが、直接音を除去する理由
  /// （spec 5.2）なので、その効果を試すにはこの折れ曲がりが要る。
  var earlyDecayFraction: Double = 0
  /// 早期減衰の成分の初期振幅（後半の成分を 1 としたときの比）。
  var earlyDecayAmplitude: Double = 0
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
      let halfWidth = pow(2.0, bandWidthOctaves / 2)
      let lowHz = centerFrequency / halfWidth
      let highHz = centerFrequency * halfWidth
      let noise: [Float]
      switch content {
      case .noise:
        noise = try bandLimitedNoise(count: count, lowHz: lowHz, highHz: highHz, seed: bandSeed)
      case .tone:
        noise = tone(count: count, frequencyHz: centerFrequency)
      }
      // 振幅は 10^(-3t/T60)（t = T60 で −60 dB）。早期減衰を指定した場合は和にする。
      for index in 0..<count {
        let time = Double(index) / sampleRateHz
        var envelope = pow(10.0, -3 * time / reverberationTime)
        if earlyDecayFraction > 0, earlyDecayAmplitude > 0 {
          envelope +=
            earlyDecayAmplitude
            * pow(10.0, -3 * time / (earlyDecayFraction * reverberationTime))
        }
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

  /// 指定した周波数の純音。
  private func tone(count: Int, frequencyHz: Double) -> [Float] {
    (0..<count).map { Float(sin(2 * Double.pi * frequencyHz * Double($0) / sampleRateHz)) }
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
