import AcousticsCore
import Foundation

/// WAV ファイルを入力にする `AudioIO`（spec 15.4）。
///
/// マイクの代わりにファイルを読み込み、通常と同じ解析（spec 5 章）を行う。
/// 読み込んだファイルは「アプリの再生系列に対する録音」として扱う。
///
/// `AudioIO` を差し替えるだけで切り替えられるので、測定の進行や解析のコードは変えない
/// （spec 16.1）。主な用途は、`/tools` で作った合成データ（既知の残響時間）を
/// 実機上で読み込み、計算全体が正しいことを確かめること。
final class FileAudioIO: AudioIO, @unchecked Sendable {
  private let signal: MultichannelSignal

  /// 読み込んだファイルの名前（画面に出す）。
  let fileName: String

  /// 事象は流さない（ファイル入力では割り込みもルート変更も起きない）。
  let events: AsyncStream<AudioIOEvent>
  private let eventContinuation: AsyncStream<AudioIOEvent>.Continuation

  /// WAV ファイルから作る。
  convenience init(contentsOf url: URL) throws {
    // ドキュメントピッカーで選んだファイルは、読み込みの間だけ権限を開く必要がある。
    let needsAccess = url.startAccessingSecurityScopedResource()
    defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
    self.init(signal: try WaveFile.read(contentsOf: url), fileName: url.lastPathComponent)
  }

  /// 読み込み済みの信号から作る。
  init(signal: MultichannelSignal, fileName: String = "(メモリ上の信号)") {
    self.signal = signal
    self.fileName = fileName
    (events, eventContinuation) = AsyncStream.makeStream(of: AudioIOEvent.self)
  }

  deinit {
    eventContinuation.finish()
  }

  func prepare() async throws -> AudioDeviceInfo {
    guard signal.frameCount > 0 else {
      throw AudioIOError.formatUnavailable(description: "ファイルが空です")
    }
    return AudioDeviceInfo(
      inputDataSource: "ファイル入力", polarPattern: nil, sampleRateHz: signal.sampleRateHz)
  }

  /// ファイルの中身をそのまま「録音」として返す。再生はしない。
  func playAndRecord(_ sequence: PlaybackSequence, tailS: Double) async throws -> RecordedAudio {
    try recorded()
  }

  /// ファイルの中身をそのまま「録音」として返す。
  func beginRecording() async throws -> any RecordingHandle {
    FileRecordingHandle(audio: try recorded())
  }

  /// 暗騒音の代わりに、先頭から指定した長さを返す。
  func record(durationS: Double) async throws -> RecordedAudio {
    let audio = try recorded()
    let count = min(Int(durationS * audio.sampleRateHz), audio.samples.count)
    return RecordedAudio(
      samples: Array(audio.samples[0..<count]), sampleRateHz: audio.sampleRateHz,
      startedAt: audio.startedAt)
  }

  var systemOutputVolume: Float {
    get async { 1.0 }
  }

  private func recorded() throws -> RecordedAudio {
    guard signal.frameCount > 0 else {
      throw AudioIOError.formatUnavailable(description: "ファイルが空です")
    }
    return RecordedAudio(
      samples: signal.monoSamples, sampleRateHz: signal.sampleRateHz, startedAt: Date())
  }
}

/// ファイル入力の録音の手（止める操作は何もしない）。
private struct FileRecordingHandle: RecordingHandle {
  let audio: RecordedAudio

  func finish() async throws -> RecordedAudio { audio }
}
