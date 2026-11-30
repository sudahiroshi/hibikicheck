import AcousticsCore
import Foundation

@testable import ReverbMeter

/// テスト用の `AudioIO`（spec 16.1：外部とのやり取りを差し替えられるようにする）。
final class MockAudioIO: AudioIO, @unchecked Sendable {
  /// `prepare()` が返す情報。
  var deviceInfo = AudioDeviceInfo(
    inputDataSource: "Bottom", polarPattern: "Omnidirectional", sampleRateHz: 48_000)
  /// `prepare()` で投げるエラー。
  var prepareError: AudioIOError?
  /// `playAndRecord` が返す録音。
  var recordedSamples: [Float] = []
  /// `playAndRecord` で投げるエラー。
  var recordError: AudioIOError?
  /// `playAndRecord` が受け取った再生系列。
  private(set) var playedSequence: [Float] = []
  /// `playAndRecord` が受け取った系列にプリロールが含まれていたか。
  private(set) var playedIncludesPreroll: Bool?
  /// `playAndRecord` が受け取った追加の録音長。
  private(set) var requestedTailS: Double?
  /// 録音にかける時間（カウントダウンや中止の確認に使う）。
  var recordingDurationS: Double = 0

  let events: AsyncStream<AudioIOEvent>
  private let continuation: AsyncStream<AudioIOEvent>.Continuation

  init() {
    (events, continuation) = AsyncStream.makeStream(of: AudioIOEvent.self)
  }

  /// 事象を流す（割り込みやルート変更の再現）。
  func send(_ event: AudioIOEvent) {
    continuation.yield(event)
  }

  func prepare() async throws -> AudioDeviceInfo {
    if let prepareError { throw prepareError }
    return deviceInfo
  }

  func playAndRecord(_ sequence: PlaybackSequence, tailS: Double) async throws -> RecordedAudio {
    playedSequence = sequence.samples
    playedIncludesPreroll = sequence.includesPreroll
    requestedTailS = tailS
    if recordingDurationS > 0 {
      try? await Task.sleep(for: .seconds(recordingDurationS))
    }
    try Task.checkCancellation()
    if let recordError { throw recordError }
    return RecordedAudio(
      samples: recordedSamples, sampleRateHz: deviceInfo.sampleRateHz, startedAt: Date())
  }

  func record(durationS: Double) async throws -> RecordedAudio {
    try await playAndRecord(
      PlaybackSequence(samples: [], signal: SignalParameters(), includesPreroll: false),
      tailS: durationS)
  }

  func beginRecording() async throws -> any RecordingHandle {
    if let recordError { throw recordError }
    return MockRecordingHandle(
      audio: RecordedAudio(
        samples: recordedSamples, sampleRateHz: deviceInfo.sampleRateHz, startedAt: Date()))
  }

  var systemOutputVolume: Float {
    get async { 1.0 }
  }
}

/// テスト用の録音の手。
struct MockRecordingHandle: RecordingHandle {
  let audio: RecordedAudio

  func finish() async throws -> RecordedAudio { audio }
}

/// テスト用の端末情報。
struct MockDeviceInfoProvider: DeviceInfoProviding {
  var information = DeviceInformation(
    model: "iPhone00,0", systemVersion: "17.0", batteryLevel: 0.8)

  func current() async -> DeviceInformation { information }
}

/// テスト用の自動ロック制御。
final class MockIdleTimer: IdleTimerControlling, @unchecked Sendable {
  private(set) var history: [Bool] = []

  func setDisabled(_ disabled: Bool) async {
    history.append(disabled)
  }
}
