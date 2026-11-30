import AVFoundation
import AcousticsCore
import Foundation

/// 実機の音声入出力（spec 4.10）。
///
/// `AVAudioEngine` で再生系列を鳴らしながら録音する。1台モードでは再生と録音が
/// 同じクロックなので、インパルス応答の切り出しは既知のスケジュールで行える（spec 5.1.3）。
///
/// 再生の遅れは端末ごとに違うが、切り出しは最初のピーク位置を基準にするため、
/// 再生開始の時刻を正確に知る必要はない。
final class DeviceAudioIO: AudioIO, @unchecked Sendable {
  private let configurator: AudioSessionConfigurator
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()

  let events: AsyncStream<AudioIOEvent>
  private let eventContinuation: AsyncStream<AudioIOEvent>.Continuation
  private var observers: [NSObjectProtocol] = []
  private var deviceInfo: AudioDeviceInfo?

  /// 設定を指定して作る。
  init(configurator: AudioSessionConfigurator = AudioSessionConfigurator()) {
    self.configurator = configurator
    (events, eventContinuation) = AsyncStream.makeStream(of: AudioIOEvent.self)
  }

  deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    eventContinuation.finish()
  }

  /// サンプリング周波数 [Hz]。
  var sampleRateHz: Double { configurator.sampleRateHz }

  // MARK: - AudioIO

  func prepare() async throws -> AudioDeviceInfo {
    guard await configurator.requestPermission() else {
      throw AudioIOError.microphonePermissionDenied
    }
    let info = try configurator.activate()
    deviceInfo = info
    startObservingSessionEvents()
    return info
  }

  func playAndRecord(_ sequence: PlaybackSequence, tailS: Double) async throws -> RecordedAudio {
    try await capture(playing: sequence.samples, extraDurationS: tailS)
  }

  func record(durationS: Double) async throws -> RecordedAudio {
    try await capture(playing: nil, extraDurationS: durationS)
  }

  func beginRecording() async throws -> any RecordingHandle {
    // 2台モードでは再生の終わりを相手から知らされてから止めるので、長さを決めずに録る
    // （spec 4.9）。上限は、系列が長引いても足りるだけの余裕を取る。
    let capture = try startCapture(playing: nil, maximumDurationS: Self.maximumRecordingS)
    return DeviceRecordingHandle(audioIO: self, capture: capture)
  }

  var systemOutputVolume: Float {
    get async { AVAudioSession.sharedInstance().outputVolume }
  }

  // MARK: - 録音

  /// 長さを決めずに録るときの上限 [s]（spec 4.9 の 2台モード）。
  ///
  /// 系列（約 22 s）に、接続のやり取りと再生の遅れ、終了後の録音を足しても収まる長さ。
  private static let maximumRecordingS = 120.0

  /// 再生（あれば）と録音を行う。
  private func capture(playing sequence: [Float]?, extraDurationS: Double) async throws
    -> RecordedAudio
  {
    let sampleRate = configurator.sampleRateHz
    let playbackDuration = sequence.map { Double($0.count) / sampleRate } ?? 0
    let totalDuration = playbackDuration + extraDurationS
    let capture = try startCapture(playing: sequence, maximumDurationS: totalDuration)

    do {
      try await Task.sleep(for: .seconds(totalDuration))
    } catch is CancellationError {
      _ = finishCapture(capture)
      throw CancellationError()
    } catch {
      _ = finishCapture(capture)
      throw AudioIOError.interrupted
    }

    return finishCapture(capture)
  }

  /// 録音（と、あれば再生）を始める。
  ///
  /// - Parameter maximumDurationS: これを超えて録らない長さ [s]。入れ物の大きさを決める。
  private func startCapture(playing sequence: [Float]?, maximumDurationS: Double) throws -> Capture
  {
    guard deviceInfo != nil else {
      throw AudioIOError.formatUnavailable(description: "prepare() を先に呼んでください")
    }
    let sampleRate = configurator.sampleRateHz
    let inputNode = engine.inputNode
    let inputFormat = inputNode.outputFormat(forBus: 0)
    guard abs(inputFormat.sampleRate - sampleRate) < 1 else {
      throw AudioIOError.formatUnavailable(
        description: "入力が \(Int(inputFormat.sampleRate)) Hz です（\(Int(sampleRate)) Hz が必要）")
    }

    // 想定より長く録れてもよいように少し余裕を持たせる。
    let buffer = RecordingBuffer(capacity: Int((maximumDurationS + 1.0) * sampleRate))

    if let sequence {
      try attachPlayer(sequence: sequence, sampleRate: sampleRate)
    }

    inputNode.installTap(onBus: 0, bufferSize: 4_096, format: inputFormat) { pcmBuffer, _ in
      buffer.append(pcmBuffer)
    }

    engine.prepare()
    do {
      try engine.start()
    } catch {
      inputNode.removeTap(onBus: 0)
      throw AudioIOError.formatUnavailable(description: "音声エンジンを開始できません: \(error)")
    }
    let startedAt = Date()
    if sequence != nil { player.play() }

    return Capture(
      buffer: buffer, startedAt: startedAt, sampleRateHz: sampleRate, isPlaying: sequence != nil)
  }

  /// 録音を止めて結果を返す。二重に呼んでも安全。
  fileprivate func finishCapture(_ capture: Capture) -> RecordedAudio {
    if capture.isPlaying, player.isPlaying { player.stop() }
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
    return RecordedAudio(
      samples: capture.buffer.samples(), sampleRateHz: capture.sampleRateHz,
      startedAt: capture.startedAt)
  }

  /// 進行中の録音。
  fileprivate final class Capture: @unchecked Sendable {
    let buffer: RecordingBuffer
    let startedAt: Date
    let sampleRateHz: Double
    let isPlaying: Bool

    init(buffer: RecordingBuffer, startedAt: Date, sampleRateHz: Double, isPlaying: Bool) {
      self.buffer = buffer
      self.startedAt = startedAt
      self.sampleRateHz = sampleRateHz
      self.isPlaying = isPlaying
    }
  }

  /// 再生ノードを用意し、再生系列を積む。
  private func attachPlayer(sequence: [Float], sampleRate: Double) throws {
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
      let pcmBuffer = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(sequence.count)),
      let channel = pcmBuffer.floatChannelData?[0]
    else {
      throw AudioIOError.formatUnavailable(description: "再生バッファを作れません")
    }
    sequence.withUnsafeBufferPointer { source in
      guard let base = source.baseAddress else { return }
      channel.update(from: base, count: sequence.count)
    }
    pcmBuffer.frameLength = AVAudioFrameCount(sequence.count)
    player.scheduleBuffer(pcmBuffer, at: nil, options: [], completionHandler: nil)
  }

  // MARK: - 割り込みとルート変更（spec 4.10）

  private func startObservingSessionEvents() {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default
    let continuation = eventContinuation

    observers.append(
      center.addObserver(
        forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
      ) { notification in
        guard
          let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw)
        else { return }
        continuation.yield(type == .began ? .interruptionBegan : .interruptionEnded)
      })

    observers.append(
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
      ) { notification in
        guard
          let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
        else { return }
        // 経路の種類が変わった場合だけ知らせる（音量変更などは対象外）。
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable, .override:
          continuation.yield(.routeChanged(reason: String(describing: reason)))
        default:
          break
        }
      })
  }
}

/// 録音したサンプルをためる入れ物。
///
/// タップの呼び出しでメモリ確保やロックを行わないよう、あらかじめ確保した領域へ書き込む
/// （spec 16.1）。`written` を書くのはタップだけで、読むのはエンジンを止めてタップを
/// 外した後だけなので、その順序によって値の見え方は保証される。
private final class RecordingBuffer: @unchecked Sendable {
  private let storage: UnsafeMutablePointer<Float>
  private let capacity: Int
  private var written = 0

  init(capacity: Int) {
    self.capacity = max(capacity, 1)
    storage = UnsafeMutablePointer<Float>.allocate(capacity: self.capacity)
    storage.initialize(repeating: 0, count: self.capacity)
  }

  deinit {
    storage.deinitialize(count: capacity)
    storage.deallocate()
  }

  /// 入力バッファの 1 チャンネル目を書き足す。
  func append(_ pcmBuffer: AVAudioPCMBuffer) {
    guard let channel = pcmBuffer.floatChannelData?[0] else { return }
    let frames = min(Int(pcmBuffer.frameLength), capacity - written)
    guard frames > 0 else { return }
    (storage + written).update(from: channel, count: frames)
    written += frames
  }

  /// 書き込まれたサンプル。エンジンを止めた後に呼ぶ。
  func samples() -> [Float] {
    Array(UnsafeBufferPointer(start: storage, count: written))
  }
}

/// 続いている録音を止める手（spec 4.9）。
private struct DeviceRecordingHandle: RecordingHandle {
  let audioIO: DeviceAudioIO
  let capture: DeviceAudioIO.Capture

  func finish() async throws -> RecordedAudio {
    audioIO.finishCapture(capture)
  }
}
