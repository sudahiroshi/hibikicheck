import Foundation

/// 多チャンネルの信号。各チャンネルは −1.0〜1.0 に正規化した振幅で持つ。
public struct MultichannelSignal: Equatable, Sendable {
  /// チャンネルごとのサンプル列。すべて同じ長さにする。
  public var channels: [[Float]]
  /// サンプリング周波数 [Hz]。
  public var sampleRateHz: Double

  /// 各要素を指定して作る。
  public init(channels: [[Float]], sampleRateHz: Double) {
    self.channels = channels
    self.sampleRateHz = sampleRateHz
  }

  /// モノラルの信号を作る。
  public init(mono samples: [Float], sampleRateHz: Double) {
    self.init(channels: [samples], sampleRateHz: sampleRateHz)
  }

  /// チャンネル数。
  public var channelCount: Int { channels.count }

  /// 1チャンネルあたりのサンプル数。
  public var frameCount: Int { channels.first?.count ?? 0 }

  /// 先頭のチャンネル。モノラルの読み込みに使う。
  public var monoSamples: [Float] { channels.first ?? [] }

  /// すべてのチャンネルの長さがそろっているか。
  public var hasUniformChannelLengths: Bool {
    channels.allSatisfy { $0.count == frameCount }
  }
}
