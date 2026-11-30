import Foundation
import Testing

@testable import AcousticsCore

/// vDSP の実数 FFT は詰め込み形式とスケーリングを間違えやすいため、
/// 小さい長さで素朴な離散フーリエ変換と突き合わせて確かめる。
@Suite("実数フーリエ変換")
struct RealFourierTransformTests {
  /// 定義どおりの離散フーリエ変換（照合用。速度は問わない）。
  private func naiveDFT(_ signal: [Float]) -> (real: [Double], imaginary: [Double]) {
    let count = signal.count
    var real = [Double](repeating: 0, count: count / 2 + 1)
    var imaginary = [Double](repeating: 0, count: count / 2 + 1)
    for bin in 0...(count / 2) {
      var sumReal = 0.0
      var sumImaginary = 0.0
      for index in 0..<count {
        let angle = -2.0 * Double.pi * Double(bin) * Double(index) / Double(count)
        sumReal += Double(signal[index]) * cos(angle)
        sumImaginary += Double(signal[index]) * sin(angle)
      }
      real[bin] = sumReal
      imaginary[bin] = sumImaginary
    }
    return (real, imaginary)
  }

  private func randomSignal(count: Int, seed: UInt64) -> [Float] {
    var generator = SplitMix64(seed: seed)
    return (0..<count).map { _ in Float(generator.nextUnitDouble() * 2 - 1) }
  }

  @Test("順変換が定義どおりの離散フーリエ変換と一致する")
  func forwardMatchesNaiveDFT() throws {
    let length = 64
    let signal = randomSignal(count: length, seed: 1)
    let transform = try RealFourierTransform(length: length)
    let spectrum = transform.forward(signal)
    let expected = naiveDFT(signal)

    #expect(spectrum.binCount == length / 2 + 1)
    for bin in 0..<spectrum.binCount {
      #expect(abs(Double(spectrum.real[bin]) - expected.real[bin]) < 1e-3)
      #expect(abs(Double(spectrum.imaginary[bin]) - expected.imaginary[bin]) < 1e-3)
    }
  }

  @Test("逆変換で元の信号に戻る")
  func roundTrip() throws {
    let length = 256
    let signal = randomSignal(count: length, seed: 2)
    let transform = try RealFourierTransform(length: length)
    let restored = transform.inverse(transform.forward(signal))
    for index in 0..<length {
      #expect(abs(restored[index] - signal[index]) < 1e-5)
    }
  }

  @Test("短い信号はゼロ詰めされる")
  func zeroPadding() throws {
    let transform = try RealFourierTransform(length: 32)
    let restored = transform.inverse(transform.forward([1, 2, 3]))
    #expect(restored.count == 32)
    #expect(abs(restored[0] - 1) < 1e-5)
    #expect(abs(restored[2] - 3) < 1e-5)
    #expect(abs(restored[3]) < 1e-5)
  }

  @Test("FFT 長は和より 1 小さい数以上の 2 のべき乗になる（spec 5.1.1）")
  func fftLengthRule() {
    #expect(RealFourierTransform.lengthForLinearConvolution(100, 29) == 128)
    #expect(RealFourierTransform.lengthForLinearConvolution(100, 30) == 256)
    #expect(RealFourierTransform.lengthForLinearConvolution(1, 1) == 8)
  }

  @Test("2 のべき乗でない長さは作れない")
  func rejectsInvalidLength() {
    #expect(throws: AcousticsError.self) { try RealFourierTransform(length: 100) }
    #expect(throws: AcousticsError.self) { try RealFourierTransform(length: 4) }
  }
}

/// 畳み込みが定義どおりになることを確かめる。
@Suite("線形畳み込み")
struct LinearConvolutionTests {
  /// 定義どおりの線形畳み込み（照合用）。
  private func naiveConvolution(_ a: [Float], _ b: [Float]) -> [Double] {
    var result = [Double](repeating: 0, count: a.count + b.count - 1)
    for i in 0..<a.count {
      for j in 0..<b.count {
        result[i + j] += Double(a[i]) * Double(b[j])
      }
    }
    return result
  }

  @Test("短い信号の畳み込みが定義どおりになる")
  func matchesNaiveConvolution() throws {
    var generator = SplitMix64(seed: 3)
    let a = (0..<37).map { _ in Float(generator.nextUnitDouble() * 2 - 1) }
    let b = (0..<21).map { _ in Float(generator.nextUnitDouble() * 2 - 1) }
    let result = try LinearConvolution.convolve(a, b)
    let expected = naiveConvolution(a, b)
    #expect(result.count == expected.count)
    for index in 0..<result.count {
      #expect(abs(Double(result[index]) - expected[index]) < 1e-4)
    }
  }

  @Test("インパルスとの畳み込みは元の信号を遅らせたものになる")
  func impulseShifts() throws {
    let signal: [Float] = [1, 2, 3, 4]
    let delay: [Float] = [0, 0, 1]
    let result = try LinearConvolution.convolve(signal, delay)
    #expect(result.count == 6)
    #expect(abs(result[0]) < 1e-5)
    #expect(abs(result[1]) < 1e-5)
    #expect(abs(result[2] - 1) < 1e-5)
    #expect(abs(result[5] - 4) < 1e-5)
  }

  @Test("空の信号は畳み込めない")
  func rejectsEmpty() {
    #expect(throws: AcousticsError.self) { try LinearConvolution.convolve([], [1]) }
  }
}

/// テストで決まった乱数列を作るための生成器（結果を再現できるようにするため）。
struct SplitMix64 {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var result = state
    result = (result ^ (result >> 30)) &* 0xBF58_476D_1CE4_E5B9
    result = (result ^ (result >> 27)) &* 0x94D0_49BB_1331_11EB
    return result ^ (result >> 31)
  }

  /// 0 以上 1 未満の一様乱数。
  mutating func nextUnitDouble() -> Double {
    Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
  }

  /// 標準正規分布に従う乱数（Box-Muller 法）。
  mutating func nextGaussian() -> Double {
    let u1 = max(nextUnitDouble(), 1e-12)
    let u2 = nextUnitDouble()
    return sqrt(-2 * log(u1)) * cos(2 * Double.pi * u2)
  }
}
