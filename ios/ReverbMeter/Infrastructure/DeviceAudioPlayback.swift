import AVFoundation
import Foundation

/// 2台モードの再生側の音声出力（spec 4.9、4.10）。
///
/// 再生しかしないのでカテゴリは `.playback`（マイクは使わない）。モードは録音側と同じ
/// `.measurement` にして、音声処理（自動ゲインなど）が入らないようにする。
final class DeviceAudioPlayback: AudioPlayback, @unchecked Sendable {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private var isPrepared = false

  func prepare() async throws {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .measurement)
      try session.setPreferredSampleRate(Self.sampleRateHz)
      try session.setActive(true)
    } catch {
      throw AudioIOError.formatUnavailable(description: "音声セッションを設定できません: \(error)")
    }
    isPrepared = true
  }

  func play(_ sequence: PlaybackSequence) async throws {
    guard isPrepared else {
      throw AudioIOError.formatUnavailable(description: "prepare() を先に呼んでください")
    }
    guard !sequence.samples.isEmpty else { return }
    let sampleRate = sequence.signal.sampleRateHz
    try schedule(sequence.samples, sampleRate: sampleRate)

    engine.prepare()
    do {
      try engine.start()
    } catch {
      throw AudioIOError.formatUnavailable(description: "音声エンジンを開始できません: \(error)")
    }
    defer {
      if player.isPlaying { player.stop() }
      if engine.isRunning { engine.stop() }
    }

    player.play()
    do {
      try await Task.sleep(for: .seconds(sequence.durationS))
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw AudioIOError.interrupted
    }
  }

  var systemOutputVolume: Float {
    get async { AVAudioSession.sharedInstance().outputVolume }
  }

  /// 再生ノードを用意し、系列を積む。
  private func schedule(_ samples: [Float], sampleRate: Double) throws {
    guard
      let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)
    else {
      throw AudioIOError.formatUnavailable(description: "再生の形式を作れません")
    }
    if player.engine == nil {
      engine.attach(player)
      engine.connect(player, to: engine.mainMixerNode, format: format)
    }
    engine.mainMixerNode.outputVolume = 1.0

    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
      let channel = buffer.floatChannelData?[0]
    else {
      throw AudioIOError.formatUnavailable(description: "再生バッファを作れません")
    }
    samples.withUnsafeBufferPointer { source in
      guard let base = source.baseAddress else { return }
      channel.update(from: base, count: samples.count)
    }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
  }

  /// 要求するサンプリング周波数 [Hz]（spec 4.1）。
  private static let sampleRateHz = 48_000.0
}
