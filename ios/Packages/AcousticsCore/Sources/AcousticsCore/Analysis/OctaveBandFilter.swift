import Foundation

/// 双二次（biquad）フィルタの係数。`a0` は 1 に正規化してある。
public struct BiquadCoefficients: Equatable, Sendable {
  /// 分子の係数。
  public var b0: Double
  /// 分子の係数。
  public var b1: Double
  /// 分子の係数。
  public var b2: Double
  /// 分母の係数。
  public var a1: Double
  /// 分母の係数。
  public var a2: Double

  /// 各係数を指定して作る。
  public init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
    self.b0 = b0
    self.b1 = b1
    self.b2 = b2
    self.a1 = a1
    self.a2 = a2
  }

  /// 指定した正規化角周波数での伝達関数の値。
  func response(atNormalizedAngularFrequency omega: Double) -> (real: Double, imaginary: Double) {
    let cos1 = cos(omega)
    let sin1 = sin(omega)
    let cos2 = cos(2 * omega)
    let sin2 = sin(2 * omega)
    let numeratorReal = b0 + b1 * cos1 + b2 * cos2
    let numeratorImaginary = -(b1 * sin1 + b2 * sin2)
    let denominatorReal = 1 + a1 * cos1 + a2 * cos2
    let denominatorImaginary = -(a1 * sin1 + a2 * sin2)
    let denominatorMagnitude =
      denominatorReal * denominatorReal + denominatorImaginary * denominatorImaginary
    guard denominatorMagnitude > 0 else { return (0, 0) }
    return (
      (numeratorReal * denominatorReal + numeratorImaginary * denominatorImaginary)
        / denominatorMagnitude,
      (numeratorImaginary * denominatorReal - numeratorReal * denominatorImaginary)
        / denominatorMagnitude
    )
  }
}

/// オクターブバンドの帯域通過フィルタ（spec 5.3）。
///
/// バターワース帯域通過を双二次フィルタの縦続接続で実現する。次数は帯域通過としての次数で、
/// 初期値の 6 次は双二次 3 段（低域通過原型 3 次）にあたる。IEC 61260 クラス 1 相当を目標とする。
///
/// 設計手順：低域通過原型の極をバターワース配置で求め、低域通過→帯域通過変換で
/// 2 倍の数の極にし、双一次変換で離散時間に移す。零点は帯域通過なので z = 1 と z = −1 に置く。
public struct OctaveBandFilter: Sendable {
  /// 対象の帯域。
  public let band: OctaveBand
  /// サンプリング周波数 [Hz]。
  public let sampleRateHz: Double
  /// 縦続接続する双二次フィルタの係数。
  public let sections: [BiquadCoefficients]

  /// 帯域とサンプリング周波数から係数を設計する。
  ///
  /// - Parameter order: 帯域通過としての次数。偶数にする（初期値 6）。
  public init(band: OctaveBand, sampleRateHz: Double, order: Int = 6) throws {
    guard sampleRateHz > 0 else {
      throw AcousticsError.invalidParameter(name: "sampleRateHz", reason: "正の値にする")
    }
    guard order >= 2, order % 2 == 0 else {
      throw AcousticsError.invalidParameter(name: "filter_order", reason: "2 以上の偶数にする")
    }
    guard band.upperEdgeHz < sampleRateHz / 2 else {
      throw AcousticsError.invalidParameter(
        name: "center_frequencies_hz",
        reason: "帯域の上端（\(band.upperEdgeHz) Hz）がナイキスト周波数を超える")
    }
    self.band = band
    self.sampleRateHz = sampleRateHz
    self.sections = try Self.design(band: band, sampleRateHz: sampleRateHz, order: order)
  }

  /// 信号に帯域通過フィルタをかける。
  public func filter(_ signal: [Float]) -> [Float] {
    var values = signal.map { Double($0) }
    for section in sections {
      applyInPlace(section, to: &values)
    }
    return values.map { Float($0) }
  }

  /// 時間反転してフィルタをかけ、再び反転する（spec 5.3）。
  ///
  /// 残響時間が短い帯域で、フィルタ自身の応答の尾が減衰曲線に混じるのを減らすため。
  public func filterTimeReversed(_ signal: [Float]) -> [Float] {
    Array(filter(Array(signal.reversed())).reversed())
  }

  private func applyInPlace(_ section: BiquadCoefficients, to values: inout [Double]) {
    // 直接形 II 転置
    var state1 = 0.0
    var state2 = 0.0
    for index in 0..<values.count {
      let input = values[index]
      let output = section.b0 * input + state1
      state1 = section.b1 * input - section.a1 * output + state2
      state2 = section.b2 * input - section.a2 * output
      values[index] = output
    }
  }

  // MARK: - 設計

  private struct Complex {
    var real: Double
    var imaginary: Double

    static func * (lhs: Complex, rhs: Complex) -> Complex {
      Complex(
        real: lhs.real * rhs.real - lhs.imaginary * rhs.imaginary,
        imaginary: lhs.real * rhs.imaginary + lhs.imaginary * rhs.real)
    }

    static func / (lhs: Complex, rhs: Complex) -> Complex {
      let magnitude = rhs.real * rhs.real + rhs.imaginary * rhs.imaginary
      return Complex(
        real: (lhs.real * rhs.real + lhs.imaginary * rhs.imaginary) / magnitude,
        imaginary: (lhs.imaginary * rhs.real - lhs.real * rhs.imaginary) / magnitude)
    }

    static func + (lhs: Complex, rhs: Complex) -> Complex {
      Complex(real: lhs.real + rhs.real, imaginary: lhs.imaginary + rhs.imaginary)
    }

    static func - (lhs: Complex, rhs: Complex) -> Complex {
      Complex(real: lhs.real - rhs.real, imaginary: lhs.imaginary - rhs.imaginary)
    }

    /// 複素数の平方根（主値）。
    var squareRoot: Complex {
      let magnitude = (real * real + imaginary * imaginary).squareRoot()
      let resultReal = ((magnitude + real) / 2).squareRoot()
      let resultImaginary = ((magnitude - real) / 2).squareRoot()
      return Complex(
        real: resultReal, imaginary: imaginary < 0 ? -resultImaginary : resultImaginary)
    }
  }

  private static func design(
    band: OctaveBand, sampleRateHz: Double, order: Int
  ) throws -> [BiquadCoefficients] {
    let sectionCount = order / 2
    // 双一次変換の前に、帯域の端の周波数をひずませておく（プリワープ）。
    let scale = 2 * sampleRateHz
    let lowerAnalog = scale * tan(Double.pi * band.lowerEdgeHz / sampleRateHz)
    let upperAnalog = scale * tan(Double.pi * band.upperEdgeHz / sampleRateHz)
    let centerAnalog = (lowerAnalog * upperAnalog).squareRoot()
    let bandwidthAnalog = upperAnalog - lowerAnalog

    // 低域通過原型（遮断 1 rad/s）のバターワース極。
    var digitalPoles: [Complex] = []
    for index in 1...sectionCount {
      let angle = Double.pi * Double(2 * index + sectionCount - 1) / Double(2 * sectionCount)
      let prototypePole = Complex(real: cos(angle), imaginary: sin(angle))
      // 低域通過→帯域通過：s² − (B p) s + ω0² = 0
      let halfProduct = Complex(
        real: prototypePole.real * bandwidthAnalog / 2,
        imaginary: prototypePole.imaginary * bandwidthAnalog / 2)
      let discriminant =
        (halfProduct * halfProduct
        - Complex(real: centerAnalog * centerAnalog, imaginary: 0)).squareRoot
      for analogPole in [halfProduct + discriminant, halfProduct - discriminant] {
        // 双一次変換：z = (1 + s/(2fs)) / (1 − s/(2fs))
        let numerator = Complex(
          real: 1 + analogPole.real / scale, imaginary: analogPole.imaginary / scale)
        let denominator = Complex(
          real: 1 - analogPole.real / scale, imaginary: -analogPole.imaginary / scale)
        digitalPoles.append(numerator / denominator)
      }
    }

    // 共役の組にまとめて双二次にする。零点は帯域通過なので z = 1 と z = −1 に 1 つずつ。
    let upperHalfPoles = digitalPoles.filter { $0.imaginary > 1e-12 }
    guard upperHalfPoles.count == sectionCount else {
      throw AcousticsError.invalidParameter(
        name: "center_frequencies_hz", reason: "この帯域とサンプリング周波数では設計できない")
    }
    var sections = upperHalfPoles.map { pole in
      BiquadCoefficients(
        b0: 1, b1: 0, b2: -1,
        a1: -2 * pole.real,
        a2: pole.real * pole.real + pole.imaginary * pole.imaginary)
    }

    // 中心周波数での利得が 1 になるようにそろえる。
    let omega = 2 * Double.pi * band.centerFrequencyHz / sampleRateHz
    var gainReal = 1.0
    var gainImaginary = 0.0
    for section in sections {
      let response = section.response(atNormalizedAngularFrequency: omega)
      let product =
        Complex(real: gainReal, imaginary: gainImaginary)
        * Complex(real: response.real, imaginary: response.imaginary)
      gainReal = product.real
      gainImaginary = product.imaginary
    }
    let magnitude = (gainReal * gainReal + gainImaginary * gainImaginary).squareRoot()
    guard magnitude > 0 else {
      throw AcousticsError.invalidParameter(
        name: "center_frequencies_hz", reason: "中心周波数での利得が 0 になった")
    }
    let perSectionGain = pow(1 / magnitude, 1 / Double(sectionCount))
    for index in sections.indices {
      sections[index].b0 *= perSectionGain
      sections[index].b1 *= perSectionGain
      sections[index].b2 *= perSectionGain
    }
    return sections
  }
}
