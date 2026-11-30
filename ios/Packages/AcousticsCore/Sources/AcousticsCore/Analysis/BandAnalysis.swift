import Foundation

/// 1つのインパルス応答を1つの帯域で解析した結果（spec 5.3、5.4）。
public struct BandAnalysis: Equatable, Sendable {
  /// 対象の帯域。
  public let band: OctaveBand
  /// 励振信号がこの帯域を鳴らしているか（spec 5.3）。false の場合、結果は参考にしない。
  public let isExcited: Bool
  /// 減衰曲線。作れなかった場合は `nil`。
  public let decayCurve: DecayCurve?
  /// 指標ごとの残響時間。必要な減衰が得られない指標は入らない（spec 5.4）。
  public let reverberationTimes: [ReverberationTimeMetric: ReverberationTimeResult]
  /// 帯域通過フィルタをかけたインパルス応答（直接音の除去前）。検証データに使う（spec 15.3）。
  public let filteredResponse: [Float]
  /// 直接音を除去した後の信号。除去しない場合は `filteredResponse` と同じ。
  public let filteredResponseAfterRemoval: [Float]
  /// 積分を始めた位置（`filteredResponse` 内のサンプル番号）。
  public let integrationStartIndex: Int

  /// 各要素を指定して作る。
  public init(
    band: OctaveBand,
    isExcited: Bool,
    decayCurve: DecayCurve?,
    reverberationTimes: [ReverberationTimeMetric: ReverberationTimeResult],
    filteredResponse: [Float],
    filteredResponseAfterRemoval: [Float],
    integrationStartIndex: Int
  ) {
    self.band = band
    self.isExcited = isExcited
    self.decayCurve = decayCurve
    self.reverberationTimes = reverberationTimes
    self.filteredResponse = filteredResponse
    self.filteredResponseAfterRemoval = filteredResponseAfterRemoval
    self.integrationStartIndex = integrationStartIndex
  }

  /// 結果として採用する値。励振されていない帯域は常に `nil`（spec 5.3）。
  public func value(of metric: ReverberationTimeMetric) -> Double? {
    guard isExcited else { return nil }
    return reverberationTimes[metric]?.seconds
  }
}

/// インパルス応答を帯域ごとに解析する（spec 5.2〜5.4）。
///
/// 手順：帯域通過フィルタ（時間反転してかける）→ 直接音の除去 → シュレーダー後方積分
/// → 直線回帰。直接音の除去を帯域分割の後に行うのは、ゼロにした段差がフィルタを通って
/// 尾を引かないようにするため（検証データの `ir_band_{fc}.wav` も同じ順序、spec 15.3）。
public enum ImpulseResponseAnalyzer {
  /// 1本のインパルス応答を全帯域について解析する。
  ///
  /// - Parameters:
  ///   - response: インパルス応答（切り出し済み）。
  ///   - sampleRateHz: サンプリング周波数。
  ///   - signal: 励振信号のパラメータ（帯域の有効性の判定に使う）。
  ///   - analysis: 解析のパラメータ。
  ///   - directRemovalMs: 直接音を除去する時間窓 [ms]。除去しない場合は `nil`（spec 5.2）。
  public static func analyze(
    response: [Float],
    sampleRateHz: Double,
    signal: SignalParameters,
    analysis: AnalysisParameters,
    directRemovalMs: Double?
  ) throws -> [BandAnalysis] {
    try analysis.bands.bands.map { band in
      try analyze(
        response: response, band: band, sampleRateHz: sampleRateHz, signal: signal,
        analysis: analysis, directRemovalMs: directRemovalMs)
    }
  }

  /// 1本のインパルス応答を1つの帯域について解析する。
  public static func analyze(
    response: [Float],
    band: OctaveBand,
    sampleRateHz: Double,
    signal: SignalParameters,
    analysis: AnalysisParameters,
    directRemovalMs: Double?
  ) throws -> BandAnalysis {
    let isExcited = band.isExcited(by: signal)
    let filter = try OctaveBandFilter(
      band: band, sampleRateHz: sampleRateHz, order: analysis.bands.filterOrder)
    // 残響時間が短い帯域でフィルタ自身の減衰が影響しないよう、時間反転してかける（spec 5.3）。
    let filtered = filter.filterTimeReversed(response)

    let peakIndex =
      ImpulseResponseExtractor.peakIndex(in: filtered, from: 0, to: filtered.count) ?? 0
    let startIndex = integrationStart(
      in: filtered, peakIndex: peakIndex,
      belowPeakDb: analysis.decay.integrationStartBelowPeakDb, band: band,
      sampleRateHz: sampleRateHz)
    var afterRemoval = filtered
    if let directRemovalMs {
      afterRemoval = DirectSoundRemover.remove(
        from: filtered, peakIndex: peakIndex, windowMs: directRemovalMs,
        sampleRateHz: sampleRateHz)
    }

    let curve = DecayCurveCalculator.decayCurve(
      of: afterRemoval, startIndex: startIndex, sampleRateHz: sampleRateHz,
      parameters: analysis.truncation)
    let times = curve.map {
      ReverberationTimeCalculator.evaluateAll($0, parameters: analysis.decay)
    }

    return BandAnalysis(
      band: band,
      isExcited: isExcited,
      decayCurve: curve,
      reverberationTimes: times ?? [:],
      filteredResponse: filtered,
      filteredResponseAfterRemoval: afterRemoval,
      integrationStartIndex: startIndex)
  }

  /// 積分を始める位置を決める。
  ///
  /// ピークから手前にさかのぼり、包絡がピークより一定 dB 低い値を下回る点まで戻る。
  /// 帯域通過フィルタや帯域制限されたインパルスは立ち上がりを時間方向に広げるため、
  /// ピークそのものから積分すると立ち上がりのエネルギーが抜ける（ISO 3382-1 の考え方）。
  ///
  /// 判定は 1 サンプルずつの値ではなく、帯域の下端の 1 周期分の窓の最大値で行う。
  /// 振動する信号では零交差でいつでも値が小さくなるため。
  static func integrationStart(
    in response: [Float], peakIndex: Int, belowPeakDb: Double, band: OctaveBand,
    sampleRateHz: Double
  ) -> Int {
    guard peakIndex > 0, peakIndex < response.count, belowPeakDb > 0, band.lowerEdgeHz > 0
    else { return max(peakIndex, 0) }
    let threshold = abs(response[peakIndex]) * Float(pow(10.0, -belowPeakDb / 20.0))
    let window = max(Int(sampleRateHz / band.lowerEdgeHz), 1)
    var index = peakIndex
    while index > 0 {
      let lower = max(index - window, 0)
      var windowPeak: Float = 0
      for position in lower..<index { windowPeak = max(windowPeak, abs(response[position])) }
      if windowPeak < threshold { break }
      index = lower
    }
    return index
  }
}
