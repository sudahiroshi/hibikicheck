import Foundation

/// 逆畳み込み後の信号から、各スイープのインパルス応答を切り出して平均する（spec 5.1.3）。
///
/// - 1台モード：再生と録音が同じクロックなので、既知のスケジュールと最初のピーク位置で切り出す。
/// - 2台モード：各スイープ由来のピークを検出して切り出し、相互相関で時間を合わせる。
public enum ImpulseResponseExtractor {
  /// 2台モードでピークを探す範囲（予定位置からのずれ）[s]。
  static let peakSearchToleranceS = 0.05
  /// 相互相関で時間を合わせる最大のずれ [s]。
  static let maximumAlignmentShiftS = 0.005
  /// 相互相関に使う区間の長さ [s]（エネルギーが集まる応答の前半だけを使う）。
  static let correlationWindowS = 0.05

  /// インパルス応答を取り出す。
  ///
  /// - Parameters:
  ///   - deconvolved: 逆畳み込み後の信号（方法 1 または方法 2 の出力）。
  ///   - excitation: 再生に使った信号。スイープの予定位置を得るために使う。
  ///   - mode: 測定モード。
  ///   - extraction: 切り出し範囲（spec 5.1.3）。
  ///   - includesPreroll: 録音側が鳴らした系列がプリロールを含むか。
  public static func extract(
    deconvolved: [Float],
    excitation: ExcitationSignal,
    mode: MeasurementMode,
    extraction: ImpulseResponseExtraction,
    includesPreroll: Bool = true
  ) throws -> ImpulseResponseSet {
    let sampleRate = excitation.parameters.sampleRateHz
    let preCount = Int((extraction.prePeakS * sampleRate).rounded())
    let postCount = Int((extraction.postPeakS * sampleRate).rounded())
    let segmentCount = preCount + postCount
    guard segmentCount > 0 else {
      throw AcousticsError.invalidParameter(name: "extraction", reason: "切り出し長が 0")
    }

    // 逆フィルタとの畳み込みでスイープ長 − 1 サンプル遅れる（方法 2 も同じになるようそろえてある）。
    let convolutionDelay = excitation.sweep.count - 1
    let expectedPeaks = excitation.sweepStartIndices(includesPreroll: includesPreroll)
      .map { $0 + convolutionDelay }
    guard let firstExpected = expectedPeaks.first else {
      throw AcousticsError.invalidParameter(name: "repeats", reason: "スイープが 1 つも無い")
    }

    // 最初のピークを探す範囲は、再生の遅れが分からないぶん広くとる。ただし
    // スイープの間隔の半分までにする。3本のピークは振幅がほぼ等しいので、
    // 範囲が次のスイープまで届くと 2 本目を最初のピークと取り違えることがある。
    // 2台モードの再生側は指示を受けてから 1.0 s 後に鳴らす（spec 4.9）が、
    // 本番の設定では間隔の半分が 3.5 s あるため足りる。
    let periodCount = Int(
      ((excitation.parameters.sweepDurationS + excitation.parameters.gapS) * sampleRate).rounded())
    let firstSearchEnd = min(firstExpected + periodCount / 2, deconvolved.count)
    guard firstSearchEnd > 0,
      let firstPeak = peakIndex(in: deconvolved, from: 0, to: firstSearchEnd)
    else {
      throw AcousticsError.impulseNotFound
    }
    let scheduleOffset = firstPeak - firstExpected

    var peaks: [Int] = []
    switch mode {
    case .single:
      // 同じクロックなので、ずれは全スイープで共通。
      peaks = expectedPeaks.map { $0 + scheduleOffset }
    case .dual:
      let tolerance = Int((Self.peakSearchToleranceS * sampleRate).rounded())
      peaks = expectedPeaks.map { expected in
        let center = expected + scheduleOffset
        let start = max(center - tolerance, 0)
        let end = min(center + tolerance, deconvolved.count)
        return peakIndex(in: deconvolved, from: start, to: end) ?? center
      }
    }

    var starts = peaks.map { $0 - preCount }
    var shifts = [Int](repeating: 0, count: starts.count)
    var responses = starts.map { segment(of: deconvolved, start: $0, count: segmentCount) }

    if mode == .dual, let reference = responses.first {
      let maximumShift = Int((Self.maximumAlignmentShiftS * sampleRate).rounded())
      let window = min(Int((Self.correlationWindowS * sampleRate).rounded()), segmentCount)
      for index in 1..<responses.count {
        let shift = bestAlignmentShift(
          reference: reference, target: responses[index], window: window, maximumShift: maximumShift
        )
        shifts[index] = shift
        starts[index] += shift
        responses[index] = segment(of: deconvolved, start: starts[index], count: segmentCount)
      }
    }

    var average = [Float](repeating: 0, count: segmentCount)
    for response in responses {
      for index in 0..<segmentCount { average[index] += response[index] }
    }
    let divisor = Float(responses.count)
    for index in 0..<segmentCount { average[index] /= divisor }

    return ImpulseResponseSet(
      sampleRateHz: sampleRate,
      responses: responses,
      average: average,
      extractionStarts: starts,
      peakOffset: preCount,
      alignmentShifts: shifts)
  }

  /// 指定した範囲で絶対値が最大になる位置。
  static func peakIndex(in signal: [Float], from start: Int, to end: Int) -> Int? {
    let lower = max(start, 0)
    let upper = min(end, signal.count)
    guard lower < upper else { return nil }
    var bestIndex = lower
    var bestValue = abs(signal[lower])
    for index in (lower + 1)..<upper where abs(signal[index]) > bestValue {
      bestValue = abs(signal[index])
      bestIndex = index
    }
    return bestIndex
  }

  /// 範囲外をゼロで埋めて切り出す。
  private static func segment(of signal: [Float], start: Int, count: Int) -> [Float] {
    var result = [Float](repeating: 0, count: count)
    for index in 0..<count {
      let position = start + index
      if position >= 0 && position < signal.count { result[index] = signal[position] }
    }
    return result
  }

  /// 相互相関が最大になるずらし量（spec 5.1.3 の2台モード）。
  static func bestAlignmentShift(
    reference: [Float], target: [Float], window: Int, maximumShift: Int
  ) -> Int {
    var bestShift = 0
    var bestCorrelation = -Double.infinity
    for shift in -maximumShift...maximumShift {
      var correlation = 0.0
      for index in 0..<window {
        let position = index + shift
        guard position >= 0, position < target.count else { continue }
        correlation += Double(reference[index]) * Double(target[position])
      }
      if correlation > bestCorrelation {
        bestCorrelation = correlation
        bestShift = shift
      }
    }
    return bestShift
  }
}
