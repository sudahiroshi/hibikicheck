import AcousticsCore
import Foundation

/// 音量テスト（spec 4.8）。
///
/// 最初の位置での本測定の前に、スイープを 1 回だけ鳴らして録音し、デジタル振幅を決める。
/// システム音量はアプリからは変えず、案内だけ出す。
struct VolumeTestRunner: Sendable {
  /// 測定のパラメータ。
  let parameters: MeasurementParameters
  /// 音量テストの判定値。
  let volumeTest: VolumeTestParameters
  /// 鳴らす系列にプリロールを含めるか（2台モードの再生側は含まない。spec 4.9）。
  var includesPreroll = true

  /// 音量テストの結果。
  struct Outcome: Equatable, Sendable {
    /// 試行ごとの記録（spec 7.3 の `volume_test`）。
    var records: [VolumeTestRecord]
    /// 決まったデジタル振幅 [dBFS]。
    var amplitudeDbfs: Double
    /// システム音量（0.0〜1.0）。
    var systemVolume: Float
    /// 利用者に伝えること。
    var advice: [Advice]
  }

  /// 利用者に伝えること（spec 4.8）。
  enum Advice: String, Equatable, Sendable {
    /// システム音量が最大でない。
    case raiseSystemVolume
    /// 録音が小さすぎる。
    case speakerBlocked
    /// 下げても音割れが収まらない。
    case stillClipping

    /// 画面に出す文面。
    var message: String {
      switch self {
      case .raiseSystemVolume:
        "本体の音量を最大にしてください。音量が小さいと正しく測れません。"
      case .speakerBlocked:
        "録音された音が小さすぎます。スピーカーやマイクがふさがれていないか確かめてください。"
      case .stillClipping:
        "音が割れています。周りが静かか、ケースでふさがれていないか確かめてください。"
      }
    }
  }

  /// 音量テストを実行する。
  ///
  /// 音割れしていればデジタル振幅を下げて繰り返し、上限に達したら打ち切る。
  func run(audioIO: any AudioIO, fileStore: any MeasurementFileStoring) async throws -> Outcome {
    var advice: [Advice] = []
    var amplitudeDbfs = parameters.signal.amplitudeDbfs
    var records: [VolumeTestRecord] = []

    for attempt in 1...max(volumeTest.maximumAttempts, 1) {
      var signal = parameters.signal
      // スイープは 1 回だけ鳴らす（spec 4.8）。
      signal.repeatCount = 1
      signal.amplitudeDbfs = amplitudeDbfs
      let excitation = try ExcitationSignal(parameters: signal)

      let recording = try await audioIO.playAndRecord(
        PlaybackSequence(excitation: excitation, includesPreroll: includesPreroll),
        tailS: Self.tailS)
      let name = MeasurementFileNames.volumeTest(attempt: attempt)
      try fileStore.writeRecording(
        recording.samples, sampleRateHz: recording.sampleRateHz, name: name)

      let peak = recording.samples.reduce(Float(0)) { max($0, abs($1)) }
      let peakDbfs = peak > 0 ? 20 * log10(Double(peak)) : -Double.infinity
      records.append(
        VolumeTestRecord(file: name, peakDbfs: peakDbfs, amplitudeDbfs: amplitudeDbfs))

      if peakDbfs >= volumeTest.clippingPeakDbfs {
        // 音割れ。デジタル振幅を下げて測り直す。
        amplitudeDbfs -= volumeTest.attenuationStepDb
        if attempt == volumeTest.maximumAttempts { advice.append(.stillClipping) }
        continue
      }
      if peakDbfs < volumeTest.lowPeakDbfs {
        advice.append(.speakerBlocked)
      }
      break
    }

    // システム音量は鳴らした後に読む。2台モードでは再生側の値が `ready` で届くため、
    // 鳴らす前には分からない（spec 4.8）。
    let systemVolume = await audioIO.systemOutputVolume
    if systemVolume < 0.999 { advice.insert(.raiseSystemVolume, at: 0) }

    return Outcome(
      records: records, amplitudeDbfs: amplitudeDbfs, systemVolume: systemVolume, advice: advice)
  }

  /// 再生が終わった後も録音を続ける長さ [s]。
  private static let tailS = 1.0
}

/// 暗騒音の録音（spec 4.7）。
///
/// 音量テストの後、最初の録音位置で 30 秒録音する。1 セッションにつき 1 回。
struct BackgroundNoiseRunner: Sendable {
  /// 録音の長さ [s]。
  let durationS: Double
  /// 帯域ごとのレベルを出すための設定。
  let bands: BandParameters

  /// 暗騒音を録音して記録を作る。
  func run(audioIO: any AudioIO, fileStore: any MeasurementFileStoring) async throws -> NoiseRecord
  {
    let recording = try await audioIO.record(durationS: durationS)
    let name = MeasurementFileNames.backgroundNoise
    try fileStore.writeRecording(
      recording.samples, sampleRateHz: recording.sampleRateHz, name: name)

    let levels = try NoiseLevelCalculator.levels(
      of: recording.samples, sampleRateHz: recording.sampleRateHz, bands: bands)
    return NoiseRecord(
      file: name, levelDbfs: levels.overallDbfs,
      bandLevelsDbfs: Dictionary(
        uniqueKeysWithValues: levels.bandDbfs.map { ($0.key.key, $0.value) }))
  }
}
