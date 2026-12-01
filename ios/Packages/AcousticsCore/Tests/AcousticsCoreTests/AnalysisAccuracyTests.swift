import Foundation
import Testing

@testable import AcousticsCore

/// 合成データでの精度（spec 13.1、plan 段階 1 の完了条件）。
@Suite("解析の精度")
struct AnalysisAccuracyTests {
  /// 低い帯域ほど長い、よくある傾向の残響時間。
  private static let truth: [Double: Double] = [
    125: 0.80, 250: 0.70, 500: 0.60, 1000: 0.55, 2000: 0.45, 4000: 0.35,
  ]

  private func room(content: SyntheticRoom.BandContent = .tone, seed: UInt64 = 1) -> SyntheticRoom {
    var room = SyntheticRoom(reverberationTimes: Self.truth, durationS: 2.0, seed: seed)
    room.content = content
    return room
  }

  @Test("決定的な合成データで T20 が真値の ±3% 以内（spec 13.1）")
  func deterministicDataWithinThreePercent() throws {
    let measurement = SyntheticMeasurement(room: room())
    let analyses = try measurement.bandAnalyses()
    let report = SyntheticMeasurement.describe(
      SyntheticMeasurement.errorTable(analyses, truth: Self.truth))

    for analysis in analyses where analysis.isExcited {
      guard let trueValue = Self.truth[analysis.band.centerFrequencyHz] else { continue }
      for metric in ReverberationTimeMetric.allCases {
        let measured = analysis.value(of: metric)
        #expect(measured != nil, "\(analysis.band.key) Hz の \(metric.rawValue) が無い\n\(report)")
        guard let measured else { continue }
        let errorPct = (measured - trueValue) / trueValue * 100
        // spec 13.1 が基準を定めているのは T20。EDT と T30 はもう少し緩く見る。
        // 250 Hz の T30 は励振の下端（f1 = 150 Hz）に近いぶん +4〜5% ずれる。
        let limit = metric == .t20 ? 3.0 : 5.0
        #expect(
          abs(errorPct) <= limit,
          "\(analysis.band.key) Hz の \(metric.rawValue) の誤差 \(errorPct)%\n\(report)")
      }
    }
  }

  @Test("雑音による合成データで T20 の平均誤差が ±3% 以内（spec 13.1）")
  func noiseDataMeanErrorWithinThreePercent() throws {
    // 雑音で作った部屋では、1回分の実現ごとに減衰曲線がゆらぐ（実際の部屋でも同じ）。
    // ゆらぎは「帯域幅 × 残響時間」が小さいほど大きく、250 Hz 帯では 1 回あたり
    // 標準偏差が 8% ほどになる。偏りが無いことを確かめるため複数の実現の平均で判定する。
    //
    // 帯域いっぱいの雑音は隣の帯域と接するため、減衰の速さが違うと解析フィルタの
    // −3 dB 端から漏れ込んで偏る。ここでは 2 オクターブ離した帯域だけを鳴らす。
    let truth: [Double: Double] = [250: 0.70, 1000: 0.55, 4000: 0.35]
    var errorsByBand: [String: [Double]] = [:]
    for seed in UInt64(1)...8 {
      var room = SyntheticRoom(reverberationTimes: truth, durationS: 2.0, seed: seed &* 7919)
      room.content = .noise
      let measurement = SyntheticMeasurement(room: room)
      for analysis in try measurement.bandAnalyses(of: try room.impulseResponse())
      where analysis.isExcited {
        guard let trueValue = truth[analysis.band.centerFrequencyHz],
          let measured = analysis.value(of: .t20)
        else { continue }
        errorsByBand[analysis.band.key, default: []].append(
          (measured - trueValue) / trueValue * 100)
      }
    }

    #expect(errorsByBand.count == 3)
    for (key, errors) in errorsByBand {
      let mean = errors.reduce(0, +) / Double(errors.count)
      let detail = errors.map { String(format: "%+.1f%%", $0) }.joined(separator: " ")
      #expect(abs(mean) <= 3, "\(key) Hz の平均誤差 \(mean)%（各回 \(detail)）")
    }
  }
  @Test("励振されない帯域は無効になる（spec 5.3、13.1）")
  func bandValidityFollowsExcitation() throws {
    let measurement = SyntheticMeasurement(room: room())
    let analyses = try measurement.bandAnalyses()

    let invalid = analyses.filter { !$0.isExcited }.map(\.band.key)
    let valid = analyses.filter(\.isExcited).map(\.band.key)
    #expect(invalid == ["125"])
    #expect(valid == ["250", "500", "1000", "2000", "4000"])
    // 無効な帯域は計算しても結果を返さない。
    for analysis in analyses where !analysis.isExcited {
      #expect(analysis.value(of: .t20) == nil)
      #expect(analysis.decayCurve != nil)
    }
  }

  @Test("1台モード相当の強い直接音では、除去により誤差が減る（spec 13.1）")
  func directSoundRemovalReducesError() throws {
    // 直接音が回帰区間を前半にずらす影響を見るため、前半の減衰が速い部屋にする。
    // 単一勾配の指数減衰では、直接音は減衰曲線を平行に下げるだけで傾きを変えない。
    var room = room()
    room.earlyDecayFraction = 0.10
    room.earlyDecayAmplitude = 4
    room.directSoundAmplitude = 100
    room.earlyReflectionDelayS = 0.003
    room.earlyReflectionAmplitude = 30

    var withRemoval = SyntheticMeasurement(room: room)
    withRemoval.mode = .single
    withRemoval.mounting = .tripod
    var withoutRemoval = withRemoval
    withoutRemoval.removesDirectSound = false

    let responses = try withRemoval.impulseResponses().average
    let removed = try withRemoval.bandAnalyses(of: responses)
    let kept = try withoutRemoval.bandAnalyses(of: responses)

    func meanAbsoluteError(_ analyses: [BandAnalysis]) -> Double {
      let errors = analyses.compactMap { analysis -> Double? in
        guard analysis.isExcited, let trueValue = Self.truth[analysis.band.centerFrequencyHz],
          let measured = analysis.value(of: .t20)
        else { return nil }
        return abs((measured - trueValue) / trueValue * 100)
      }
      return errors.reduce(0, +) / Double(errors.count)
    }

    let errorWithRemoval = meanAbsoluteError(removed)
    let errorWithoutRemoval = meanAbsoluteError(kept)
    #expect(
      errorWithRemoval < errorWithoutRemoval,
      "除去あり \(errorWithRemoval)% / 除去なし \(errorWithoutRemoval)%")
    #expect(errorWithRemoval <= 3, "除去ありの平均誤差 \(errorWithRemoval)%")

    // 帯域ごとに見ても除去したほうが真値に近い。
    for (removedBand, keptBand) in zip(removed, kept) where removedBand.isExcited {
      guard let trueValue = Self.truth[removedBand.band.centerFrequencyHz],
        let a = removedBand.value(of: .t20), let b = keptBand.value(of: .t20)
      else { continue }
      #expect(
        abs(a - trueValue) < abs(b - trueValue),
        "\(removedBand.band.key) Hz 除去あり \(a) s / 除去なし \(b) s / 真値 \(trueValue) s")
    }
  }

  @Test("残響の短い部屋で直接音が支配的でも T20 が真値の ±3% 以内（spec 5.2）")
  func strongDirectSoundInADeadRoom() throws {
    // 実機（1台モード、残響 0.24 s 程度の部屋）で見つかった状況の再現。
    // 再生と録音が数 cm しか離れていないため、直接音が残響の尾部より桁違いに大きい。
    // 除去をピーク以降だけにすると、時間反転フィルタリング（spec 5.3）でピークより前へ
    // 広がった直接音が残り、T20 の回帰区間がその落ち込みに入ってしまう。
    let truth: [Double: Double] = [250: 0.30, 500: 0.26, 1000: 0.25, 2000: 0.24, 4000: 0.22]
    var room = SyntheticRoom(reverberationTimes: truth, durationS: 1.5, seed: 1)
    room.content = .tone
    room.directSoundAmplitude = 2_000

    var measurement = SyntheticMeasurement(room: room)
    measurement.mode = .single
    measurement.mounting = .furniture

    // 250 Hz は見ない。ここでの直接音は全帯域で同じ強さの単発インパルスだが、実際の
    // 端末のスピーカーは低い帯域をほとんど鳴らさない（実機のデータでも 250 Hz には
    // 直接音の落ち込みが出ていない）。加えて除去窓 2 ms は 250 Hz の 1 周期（4 ms）より
    // 短く、帯域フィルタの鳴りが窓から出てしまう。
    let checkedBands: Set<Double> = [500, 1000, 2000, 4000]

    let analyses = try measurement.bandAnalyses()
    let report = SyntheticMeasurement.describe(
      SyntheticMeasurement.errorTable(analyses, truth: truth))
    for analysis in analyses where analysis.isExcited {
      guard checkedBands.contains(analysis.band.centerFrequencyHz),
        let trueValue = truth[analysis.band.centerFrequencyHz]
      else { continue }
      let measured = analysis.value(of: .t20)
      #expect(measured != nil, "\(analysis.band.key) Hz の T20 が無い\n\(report)")
      guard let measured else { continue }
      let errorPct = (measured - trueValue) / trueValue * 100
      #expect(
        abs(errorPct) <= 3,
        "\(analysis.band.key) Hz の T20 の誤差 \(errorPct)%\n\(report)")
    }
  }

  @Test("非線形ひずみの高調波が負の時刻に分かれる（spec 13.1）")
  func harmonicDistortionAppearsBeforeTheImpulse() throws {
    var clean = SyntheticMeasurement(room: room())
    clean.noiseLevelDbfs = nil
    var distorted = clean
    distorted.distortion = (second: 0.2, third: 0.1)

    // ESS では n 次の高調波が L·ln(n) だけ前に現れる（L = T / ln(f2/f1)）。
    let decayTimeConstant = ExcitationSignal.decayTimeConstant(clean.signal)
    let sampleRate = clean.signal.sampleRateHz

    func energy(_ measurement: SyntheticMeasurement, beforePeakS: Double) throws -> Double {
      let (deconvolved, _) = try measurement.deconvolved()
      guard
        let peak = ImpulseResponseExtractor.peakIndex(
          in: deconvolved, from: 0, to: deconvolved.count)
      else { return 0 }
      let center = peak - Int(beforePeakS * sampleRate)
      let half = Int(0.03 * sampleRate)
      let start = max(center - half, 0)
      let end = min(max(center + half, start + 1), deconvolved.count)
      return deconvolved[start..<end].reduce(0.0) { $0 + Double($1) * Double($1) }
    }

    for order in [2.0, 3.0] {
      let position = decayTimeConstant * log(order)
      let ratioDb =
        10
        * log10(
          try energy(distorted, beforePeakS: position)
            / max(try energy(clean, beforePeakS: position), Double.leastNormalMagnitude))
      #expect(ratioDb > 20, "\(Int(order)) 次高調波（ピークの \(position) s 前）の比 \(ratioDb) dB")
    }

  }
  @Test("方法 1 と方法 2 の T20 の差が有効な帯域で 2% 以内（spec 13.1、15.5）")
  func bothMethodsAgree() throws {
    let measurement = SyntheticMeasurement(room: room())
    let (method1, excitation) = try measurement.deconvolved()
    let method2 = try SpectralDeconvolution.deconvolve(
      recording: try measurement.room.recording(
        of: excitation.sequence(), noiseLevelDbfs: measurement.noiseLevelDbfs),
      sweep: excitation.sweep, signal: measurement.signal,
      regularization: measurement.analysis.regularization)

    func t20Values(_ deconvolved: [Float]) throws -> [String: Double] {
      let set = try ImpulseResponseExtractor.extract(
        deconvolved: deconvolved, excitation: excitation, mode: measurement.mode,
        extraction: measurement.analysis.extraction)
      var values: [String: Double] = [:]
      for analysis in try measurement.bandAnalyses(of: set.average) where analysis.isExcited {
        values[analysis.band.key] = analysis.value(of: .t20)
      }
      return values
    }

    let first = try t20Values(method1)
    let second = try t20Values(method2)
    #expect(!first.isEmpty)
    for (key, value) in first {
      guard let other = second[key] else {
        Issue.record("\(key) Hz が方法 2 で得られていない")
        continue
      }
      let differencePct = abs(other - value) / value * 100
      #expect(differencePct <= 2, "\(key) Hz の差 \(differencePct)%（\(value) s / \(other) s）")
    }
  }
}
