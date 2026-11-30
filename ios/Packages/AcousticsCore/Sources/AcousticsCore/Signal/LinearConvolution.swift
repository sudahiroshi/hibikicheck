import Foundation

/// 線形畳み込み（spec 5.1.1）。
///
/// FFT 長は「2つの信号の長さの和 − 1」以上の 2 のべき乗にゼロ詰めする。
/// 循環畳み込みによる回り込みを防ぎ、ESS の逆畳み込みで高調波ひずみが
/// 負の時刻に分離されるようにするため（spec 5.1.1）。
public enum LinearConvolution {
  /// 2つの信号を線形畳み込みする。結果の長さは `a.count + b.count - 1`。
  public static func convolve(_ a: [Float], _ b: [Float]) throws -> [Float] {
    guard !a.isEmpty, !b.isEmpty else {
      throw AcousticsError.insufficientData(required: 1, actual: min(a.count, b.count))
    }
    let length = RealFourierTransform.lengthForLinearConvolution(a.count, b.count)
    let transform = try RealFourierTransform(length: length)
    return convolve(a, b, using: transform)
  }

  /// 変換を使い回して畳み込む。`transform` の長さが足りない場合は回り込みが起きるため、
  /// `RealFourierTransform.lengthForLinearConvolution` で求めた長さで作ること。
  public static func convolve(
    _ a: [Float], _ b: [Float], using transform: RealFourierTransform
  ) -> [Float] {
    let product = transform.forward(a).multiplied(by: transform.forward(b))
    let full = transform.inverse(product)
    let count = min(a.count + b.count - 1, full.count)
    return Array(full[0..<count])
  }
}
