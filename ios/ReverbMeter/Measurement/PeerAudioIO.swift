import AcousticsCore
import Foundation

/// 2台モードの録音側の音声入出力（spec 4.9）。
///
/// 再生だけを再生側の端末に任せ、録音は自分で行う。`AudioIO` として振る舞うので、
/// 音量テスト・暗騒音・テイクの進行は1台モードと同じコードが動く（spec 16.1）。
///
/// 手順（spec 4.9）：
/// 1. `prepare` を送る（信号パラメータ、デジタル振幅、テイク ID）
/// 2. `ready` を待つ（システム音量と機種情報が返る）
/// 3. 録音を始めて `play` を送る
/// 4. `done` を待ち、その後 3.0 s 録音を続けて止める
struct PeerAudioIO: AudioIO {
  /// 自分の端末の音声入出力（録音に使う）。
  let local: any AudioIO
  /// 接続の管理。
  let session: PeerSession
  /// 待ち時間。
  let timeouts: PeerTimeouts

  /// `done` を受け取った後も録音を続ける長さ [s]（spec 4.9）。
  static let postDoneS = 3.0
  /// 再生側が `play` を受け取ってから鳴らすまでの長さ [s]（spec 4.9）。
  static let playDelayS = 1.0

  func prepare() async throws -> AudioDeviceInfo {
    try await local.prepare()
  }

  func playAndRecord(_ sequence: PlaybackSequence, tailS: Double) async throws -> RecordedAudio {
    try await session.send(
      .prepare(
        takeID: UUID(), amplitudeDbfs: sequence.signal.amplitudeDbfs, signal: sequence.signal,
        includesPreroll: sequence.includesPreroll))
    _ = try await session.next(waitingFor: "準備", timeoutS: timeouts.readyS) { message in
      if case .ready = message { return true }
      return false
    }

    let handle = try await local.beginRecording()
    do {
      try await session.send(.play)
      _ = try await session.next(
        waitingFor: "再生の終わり",
        timeoutS: Self.playDelayS + sequence.durationS + timeouts.doneMarginS
      ) { $0 == .done }

      // 再生が終わった後も録音を続ける（spec 4.9）。切り出しに要る長さは確保する。
      try await Task.sleep(for: .seconds(max(tailS, Self.postDoneS)))
    } catch {
      _ = try? await handle.finish()
      throw error
    }
    return try await handle.finish()
  }

  func record(durationS: Double) async throws -> RecordedAudio {
    // 暗騒音は録音側だけで測る（再生側は鳴らさない。spec 4.7）。
    try await local.record(durationS: durationS)
  }

  func beginRecording() async throws -> any RecordingHandle {
    try await local.beginRecording()
  }

  /// 2台モードで確かめるのは再生側の音量（spec 4.8）。
  var systemOutputVolume: Float {
    get async { await session.peerVolume }
  }

  var events: AsyncStream<AudioIOEvent> { local.events }
}
