import Foundation

/// 暗騒音のレベル（spec 4.7、7.3 の `noise`）。
public struct NoiseLevels: Equatable, Sendable {
  /// 全体のレベル（実効値）[dBFS]。
  public let overallDbfs: Double
  /// 帯域ごとのレベル [dBFS]。キーは中心周波数。
  public let bandDbfs: [OctaveBand: Double]

  /// 各要素を指定して作る。
  public init(overallDbfs: Double, bandDbfs: [OctaveBand: Double]) {
    self.overallDbfs = overallDbfs
    self.bandDbfs = bandDbfs
  }
}

/// 暗騒音のレベルを計算する。
public enum NoiseLevelCalculator {
  /// 実効値のレベル [dBFS]。
  public static func levelDbfs(_ samples: [Float]) -> Double {
    guard !samples.isEmpty else { return -Double.infinity }
    let meanSquare = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
    return 10 * log10(max(meanSquare, Double.leastNormalMagnitude))
  }

  /// 全体と帯域ごとのレベルを求める。
  public static func levels(
    of samples: [Float], sampleRateHz: Double, bands: BandParameters
  ) throws -> NoiseLevels {
    var bandLevels: [OctaveBand: Double] = [:]
    for band in bands.bands {
      let filter = try OctaveBandFilter(
        band: band, sampleRateHz: sampleRateHz, order: bands.filterOrder)
      bandLevels[band] = levelDbfs(filter.filter(samples))
    }
    return NoiseLevels(overallDbfs: levelDbfs(samples), bandDbfs: bandLevels)
  }
}
