import Foundation

/// シュレーダー後方積分で作った減衰曲線（spec 5.4）。
public struct DecayCurve: Equatable, Sendable {
  /// 始点を 0 dB とした減衰量 [dB]。
  public let levelsDb: [Double]
  /// サンプリング周波数 [Hz]。
  public let sampleRateHz: Double
  /// 積分を打ち切ったサンプル位置（始点からの相対位置）。
  public let truncationIndex: Int
  /// 打ち切り点での暗騒音のレベル（始点を 0 dB とした相対値）[dB]。
  public let noiseLevelDb: Double
  /// 打ち切り点を求める計算が収束したか。
  public let converged: Bool

  /// 各要素を指定して作る。
  public init(
    levelsDb: [Double], sampleRateHz: Double, truncationIndex: Int, noiseLevelDb: Double,
    converged: Bool
  ) {
    self.levelsDb = levelsDb
    self.sampleRateHz = sampleRateHz
    self.truncationIndex = truncationIndex
    self.noiseLevelDb = noiseLevelDb
    self.converged = converged
  }

  /// 使える減衰の幅 [dB]（始点から暗騒音まで）。品質チェックに使う（spec 5.5）。
  public var usableRangeDb: Double { -noiseLevelDb }

  /// 指定した時刻 [s] に対応する位置。
  public func index(atTimeS time: Double) -> Int { Int((time * sampleRateHz).rounded()) }

  /// 指定した位置の時刻 [s]。
  public func timeS(atIndex index: Int) -> Double { Double(index) / sampleRateHz }
}

/// 減衰曲線の計算（spec 5.4）。
///
/// 暗騒音の影響を取り除くため、Lundeby 法（簡略版）で積分の打ち切り点を求めてから
/// シュレーダー後方積分を行う。
///
/// 参考：M. Lundeby et al., "Uncertainties of measurements in room acoustics",
/// Acustica 81 (1995)。ISO 3382-2 の付属書も参照。
public enum DecayCurveCalculator {
  /// 帯域ごとのインパルス応答から減衰曲線を作る。
  ///
  /// - Parameters:
  ///   - response: 帯域通過フィルタをかけたインパルス応答。
  ///   - startIndex: 積分を始める位置（通常はピーク位置、直接音を除去した場合はその直後）。
  ///   - sampleRateHz: サンプリング周波数。
  ///   - parameters: 打ち切り点の求め方のパラメータ。
  public static func decayCurve(
    of response: [Float], startIndex: Int, sampleRateHz: Double, parameters: LundebyParameters
  ) -> DecayCurve? {
    guard startIndex >= 0, startIndex < response.count, sampleRateHz > 0 else { return nil }
    let energy = response[startIndex...].map { Double($0) * Double($0) }
    guard energy.count > 2 else { return nil }

    let truncation = lundebyTruncation(
      energy: energy, sampleRateHz: sampleRateHz, parameters: parameters)
    let limit = min(max(truncation.index, 2), energy.count)

    // 後方積分：E[i] = Σ_{j≥i} h²[j]（打ち切り点まで）。
    var integral = [Double](repeating: 0, count: limit)
    var running = 0.0
    for index in stride(from: limit - 1, through: 0, by: -1) {
      running += energy[index]
      integral[index] = running
    }
    guard let total = integral.first, total > 0 else { return nil }
    let levels = integral.map { 10 * log10(max($0 / total, Double.leastNormalMagnitude)) }

    return DecayCurve(
      levelsDb: levels, sampleRateHz: sampleRateHz, truncationIndex: limit,
      noiseLevelDb: truncation.noiseLevelDb, converged: truncation.converged)
  }

  /// Lundeby 法（簡略版）で打ち切り点と暗騒音レベルを求める。
  ///
  /// 手順：
  /// 1. 末尾の一定割合から暗騒音を推定する。
  /// 2. 一定時間ごとに平均した二乗応答を dB にし、ピーク側から「暗騒音＋余裕」までを直線回帰する。
  /// 3. 回帰直線と「暗騒音＋余裕」が交わる時刻を打ち切り点とする。
  /// 4. 打ち切り点の後ろから暗騒音を取り直して 2〜3 を繰り返す。
  static func lundebyTruncation(
    energy: [Double], sampleRateHz: Double, parameters: LundebyParameters
  ) -> (index: Int, noiseLevelDb: Double, converged: Bool) {
    let blockSamples = max(Int((parameters.blockDurationS * sampleRateHz).rounded()), 1)
    let blockCount = energy.count / blockSamples
    guard blockCount >= 4 else {
      return (energy.count, -Double.infinity, false)
    }

    var blockLevelsDb = [Double](repeating: 0, count: blockCount)
    for block in 0..<blockCount {
      let start = block * blockSamples
      let mean = energy[start..<(start + blockSamples)].reduce(0, +) / Double(blockSamples)
      blockLevelsDb[block] = 10 * log10(max(mean, Double.leastNormalMagnitude))
    }
    guard let peakDb = blockLevelsDb.max() else {
      return (energy.count, -Double.infinity, false)
    }
    for block in 0..<blockCount { blockLevelsDb[block] -= peakDb }

    var noiseDb = meanLevelDb(energy, from: energy.count - max(energy.count / 10, 1)) - peakDb
    var crosspointBlock = blockCount
    var converged = false

    for _ in 0..<max(parameters.maximumIterations, 1) {
      guard
        let line = regressionLine(
          blockLevelsDb: blockLevelsDb,
          upperDb: parameters.regressionUpperDb,
          lowerDb: noiseDb + parameters.marginAboveNoiseDb)
      else { break }
      guard line.slope < 0 else { break }

      let target = noiseDb + parameters.crosspointMarginDb
      let newCrosspoint = Int(((target - line.intercept) / line.slope).rounded())
      guard newCrosspoint > 0 else { break }

      let changed = abs(newCrosspoint - crosspointBlock)
      crosspointBlock = min(newCrosspoint, blockCount)
      if changed <= 1 {
        converged = true
        break
      }

      // 打ち切り点より後ろから暗騒音を取り直す。十分な長さが残っていない場合は前の値を使う。
      let noiseStart = (crosspointBlock + max(blockCount / 10, 1)) * blockSamples
      if noiseStart < energy.count - blockSamples {
        noiseDb = meanLevelDb(energy, from: noiseStart) - peakDb
      }
    }

    let index = min(max(crosspointBlock * blockSamples, blockSamples), energy.count)
    return (index, noiseDb, converged)
  }

  /// 指定した位置から末尾までの平均エネルギーの dB 値。
  private static func meanLevelDb(_ energy: [Double], from start: Int) -> Double {
    let lower = max(min(start, energy.count - 1), 0)
    let slice = energy[lower...]
    guard !slice.isEmpty else { return -Double.infinity }
    let mean = slice.reduce(0, +) / Double(slice.count)
    return 10 * log10(max(mean, Double.leastNormalMagnitude))
  }

  /// 指定した dB の範囲で直線回帰する（横軸は区間番号）。
  private static func regressionLine(
    blockLevelsDb: [Double], upperDb: Double, lowerDb: Double
  ) -> (slope: Double, intercept: Double)? {
    guard upperDb > lowerDb else { return nil }
    var first: Int?
    var last: Int?
    for (index, level) in blockLevelsDb.enumerated() {
      if first == nil, level <= upperDb { first = index }
      if first != nil, level >= lowerDb { last = index }
      if first != nil, level < lowerDb { break }
    }
    guard let start = first, let end = last, end - start >= 2 else { return nil }
    return leastSquares(blockLevelsDb[start...end], offset: start)
  }

  /// 最小二乗法による直線あてはめ。
  static func leastSquares(
    _ values: ArraySlice<Double>, offset: Int
  ) -> (slope: Double, intercept: Double) {
    let count = Double(values.count)
    var sumX = 0.0
    var sumY = 0.0
    var sumXY = 0.0
    var sumXX = 0.0
    for (index, value) in values.enumerated() {
      let x = Double(index + offset)
      sumX += x
      sumY += value
      sumXY += x * value
      sumXX += x * x
    }
    let denominator = count * sumXX - sumX * sumX
    guard abs(denominator) > 0 else { return (0, sumY / count) }
    let slope = (count * sumXY - sumX * sumY) / denominator
    return (slope, (sumY - slope * sumX) / count)
  }
}
