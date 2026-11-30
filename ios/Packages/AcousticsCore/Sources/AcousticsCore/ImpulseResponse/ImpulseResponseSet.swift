import Foundation

/// 1テイクから取り出したインパルス応答（spec 5.1.3、7.2）。
///
/// 各スイープに対応する応答と、それらを平均した応答を持つ。
/// `ir_{pos}_t{n}.wav` の 4 チャンネル（スイープ1, 2, 3, 平均）はこの内容をそのまま書き出す。
public struct ImpulseResponseSet: Equatable, Sendable {
  /// サンプリング周波数 [Hz]。
  public let sampleRateHz: Double
  /// スイープごとのインパルス応答。
  public let responses: [[Float]]
  /// 平均したインパルス応答。
  public let average: [Float]
  /// 逆畳み込み後の信号における各応答の切り出し開始位置（spec 15.3.1 に記録する）。
  public let extractionStarts: [Int]
  /// 切り出した応答の中でのピーク位置（全応答で共通）。
  public let peakOffset: Int
  /// 2台モードで相互相関により補正したサンプル数（1本目は 0）。
  public let alignmentShifts: [Int]

  /// 各要素を指定して作る。
  public init(
    sampleRateHz: Double,
    responses: [[Float]],
    average: [Float],
    extractionStarts: [Int],
    peakOffset: Int,
    alignmentShifts: [Int]
  ) {
    self.sampleRateHz = sampleRateHz
    self.responses = responses
    self.average = average
    self.extractionStarts = extractionStarts
    self.peakOffset = peakOffset
    self.alignmentShifts = alignmentShifts
  }

  /// 書き出し用の 4 チャンネル信号（スイープ1〜3、平均）（spec 7.2）。
  public var multichannelSignal: MultichannelSignal {
    MultichannelSignal(channels: responses + [average], sampleRateHz: sampleRateHz)
  }
}
