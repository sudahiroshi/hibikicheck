import Accelerate
import Foundation

/// 実数信号の離散フーリエ変換（spec 5.1.1）。
///
/// `Accelerate`（vDSP）の実数 FFT を使う。スケーリングは数学の定義に合わせてあり、
/// 順変換は `X[k] = Σ x[n] exp(-2πi k n / N)`、逆変換は `1/N` を含む。
/// したがって `inverse(forward(x))` は元の信号に戻る。
///
/// 変換長ごとに三角関数表を作るため、同じ長さで何度も変換する場合は
/// このインスタンスを使い回す。スレッド間では共有しない。
public final class RealFourierTransform {
  /// 変換長 N（2 のべき乗）。
  public let length: Int

  private let log2n: vDSP_Length
  private let setup: FFTSetup

  /// 変換長を指定して作る。長さは 8 以上の 2 のべき乗でなければならない。
  public init(length: Int) throws {
    guard length >= 8, length & (length - 1) == 0 else {
      throw AcousticsError.invalidParameter(
        name: "length", reason: "FFT 長は 8 以上の 2 のべき乗にする（指定値 \(length)）")
    }
    let log2n = vDSP_Length(Int(log2(Double(length)).rounded()))
    guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
      throw AcousticsError.invalidParameter(name: "length", reason: "FFT の初期化に失敗した")
    }
    self.length = length
    self.log2n = log2n
    self.setup = setup
  }

  deinit {
    vDSP_destroy_fftsetup(setup)
  }

  /// 線形畳み込みに必要な FFT 長を返す（spec 5.1.1）。
  ///
  /// 「録音長＋逆フィルタ長−1」以上の最小の 2 のべき乗。循環畳み込みによる回り込みを防ぐ。
  public static func lengthForLinearConvolution(_ countA: Int, _ countB: Int) -> Int {
    lengthAtLeast(max(countA + countB - 1, 1))
  }

  /// 指定した数以上の最小の 2 のべき乗（最小 8）。
  public static func lengthAtLeast(_ count: Int) -> Int {
    var length = 8
    while length < count { length *= 2 }
    return length
  }

  /// 順変換。信号は変換長までゼロ詰めし、長すぎる場合は切り捨てる。
  public func forward(_ signal: [Float]) -> RealSpectrum {
    let half = length / 2
    let input = UnsafeMutablePointer<Float>.allocate(capacity: length)
    input.initialize(repeating: 0, count: length)
    defer {
      input.deinitialize(count: length)
      input.deallocate()
    }
    for index in 0..<min(signal.count, length) {
      input[index] = signal[index]
    }

    let realParts = UnsafeMutablePointer<Float>.allocate(capacity: half)
    let imaginaryParts = UnsafeMutablePointer<Float>.allocate(capacity: half)
    realParts.initialize(repeating: 0, count: half)
    imaginaryParts.initialize(repeating: 0, count: half)
    defer {
      realParts.deinitialize(count: half)
      realParts.deallocate()
      imaginaryParts.deinitialize(count: half)
      imaginaryParts.deallocate()
    }

    var split = DSPSplitComplex(realp: realParts, imagp: imaginaryParts)
    input.withMemoryRebound(to: DSPComplex.self, capacity: half) { interleaved in
      vDSP_ctoz(interleaved, 2, &split, 1, vDSP_Length(half))
    }
    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))

    // vDSP の実数 FFT は詰め込み形式（realp[0] に直流、imagp[0] にナイキスト）で、
    // 値は数学的な定義の 2 倍になる。ここで素直な形に開く。
    var real = [Float](repeating: 0, count: half + 1)
    var imaginary = [Float](repeating: 0, count: half + 1)
    real[0] = realParts[0] * 0.5
    real[half] = imaginaryParts[0] * 0.5
    for bin in 1..<half {
      real[bin] = realParts[bin] * 0.5
      imaginary[bin] = imaginaryParts[bin] * 0.5
    }
    return RealSpectrum(real: real, imaginary: imaginary, fftLength: length)
  }

  /// 逆変換。長さ N の実数信号を返す。
  public func inverse(_ spectrum: RealSpectrum) -> [Float] {
    let half = length / 2
    let realParts = UnsafeMutablePointer<Float>.allocate(capacity: half)
    let imaginaryParts = UnsafeMutablePointer<Float>.allocate(capacity: half)
    realParts.initialize(repeating: 0, count: half)
    imaginaryParts.initialize(repeating: 0, count: half)
    defer {
      realParts.deinitialize(count: half)
      realParts.deallocate()
      imaginaryParts.deinitialize(count: half)
      imaginaryParts.deallocate()
    }

    realParts[0] = spectrum.real[0] * 2
    imaginaryParts[0] = spectrum.real[half] * 2
    for bin in 1..<half {
      realParts[bin] = spectrum.real[bin] * 2
      imaginaryParts[bin] = spectrum.imaginary[bin] * 2
    }

    var split = DSPSplitComplex(realp: realParts, imagp: imaginaryParts)
    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Inverse))

    let output = UnsafeMutablePointer<Float>.allocate(capacity: length)
    output.initialize(repeating: 0, count: length)
    defer {
      output.deinitialize(count: length)
      output.deallocate()
    }
    output.withMemoryRebound(to: DSPComplex.self, capacity: half) { interleaved in
      vDSP_ztoc(&split, 1, interleaved, 2, vDSP_Length(half))
    }
    // 詰め込みの 2 倍と逆変換の N 倍を戻す。
    var scale = Float(1.0 / (2.0 * Double(length)))
    vDSP_vsmul(output, 1, &scale, output, 1, vDSP_Length(length))
    return [Float](UnsafeBufferPointer(start: output, count: length))
  }
}

/// 実数信号のスペクトル（0 Hz からナイキストまでの `N/2 + 1` 本）。
public struct RealSpectrum: Equatable, Sendable {
  /// 実部。
  public var real: [Float]
  /// 虚部。直流とナイキストの虚部は 0。
  public var imaginary: [Float]
  /// 元の FFT 長 N。
  public let fftLength: Int

  /// 各要素を指定して作る。
  public init(real: [Float], imaginary: [Float], fftLength: Int) {
    self.real = real
    self.imaginary = imaginary
    self.fftLength = fftLength
  }

  /// スペクトルの本数（`N/2 + 1`）。
  public var binCount: Int { fftLength / 2 + 1 }

  /// 1 本あたりの周波数間隔 [Hz]。
  public func binWidthHz(sampleRateHz: Double) -> Double {
    sampleRateHz / Double(fftLength)
  }

  /// 指定した本の中心周波数 [Hz]。
  public func frequencyHz(bin: Int, sampleRateHz: Double) -> Double {
    Double(bin) * binWidthHz(sampleRateHz: sampleRateHz)
  }

  /// 要素ごとの複素数の積。畳み込みに使う。
  public func multiplied(by other: RealSpectrum) -> RealSpectrum {
    var result = self
    for bin in 0..<binCount {
      let realPart = real[bin] * other.real[bin] - imaginary[bin] * other.imaginary[bin]
      let imaginaryPart = real[bin] * other.imaginary[bin] + imaginary[bin] * other.real[bin]
      result.real[bin] = realPart
      result.imaginary[bin] = imaginaryPart
    }
    // 直流とナイキストは実数なので虚部を落とす。
    result.imaginary[0] = 0
    result.imaginary[binCount - 1] = 0
    return result
  }

  /// 各本の振幅の 2 乗。
  public var powerSpectrum: [Float] {
    (0..<binCount).map { real[$0] * real[$0] + imaginary[$0] * imaginary[$0] }
  }
}
