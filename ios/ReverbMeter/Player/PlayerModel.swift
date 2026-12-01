import AcousticsCore
import Foundation
import Observation

/// 2台モードの再生側の進行（spec 4.9）。
///
/// 録音側からの指示で鳴らすだけで、音声データは保存も送信もしない。
/// 返すのは機種名と iOS のバージョン、システム音量だけ（spec 4.9）。
@MainActor
@Observable
final class PlayerModel {
  /// 画面に出す状態。
  enum Stage: Equatable {
    /// 録音側からの接続を待っている。
    case waiting
    /// つながった。指示を待っている。
    case connected
    /// 信号を用意している。
    case preparing
    /// 鳴らしている。
    case playing
    /// 接続が切れた。
    case disconnected
    /// 失敗した。
    case failed(message: String)
  }

  private(set) var stage: Stage = .waiting
  /// つながっている相手（録音側）。
  private(set) var recorder: PeerDevice?
  /// 自分のシステム音量（0.0〜1.0）。
  private(set) var systemVolume: Float = 1.0
  /// 鳴らした回数（画面の目安）。
  private(set) var playCount = 0

  private let session: PeerSession
  private let playback: any AudioPlayback
  private let device: DeviceInformation
  private let idleTimer: any IdleTimerControlling
  private var loop: Task<Void, Never>?

  /// 依存をすべて指定して作る。
  init(
    session: PeerSession,
    playback: any AudioPlayback,
    device: DeviceInformation,
    idleTimer: any IdleTimerControlling = SystemIdleTimer()
  ) {
    self.session = session
    self.playback = playback
    self.device = device
    self.idleTimer = idleTimer
  }

  /// 待ち受けを始める。
  func start() async {
    guard loop == nil else { return }
    await idleTimer.setDisabled(true)
    do {
      try await session.start()
      try await playback.prepare()
      systemVolume = await playback.systemOutputVolume
    } catch let error as AudioIOError {
      stage = .failed(message: UserFacingMessages.message(for: error))
      return
    } catch let error as PeerLinkError {
      stage = .failed(message: error.message)
      return
    } catch {
      stage = .failed(message: UserFacingMessages.message(forUnknown: error, while: "準備"))
      return
    }
    loop = Task { [weak self] in await self?.handleMessages() }
  }

  /// 待ち受けを終える。
  func stop() async {
    loop?.cancel()
    loop = nil
    await session.stop()
    await idleTimer.setDisabled(false)
    stage = .waiting
    recorder = nil
  }

  /// 録音側からの指示を順に処理する。
  ///
  /// つながっていない間は待つ。接続が切れても待ち受けは続けるので、録音側がつなぎ直せば
  /// そのまま測定を再開できる（spec 4.9）。
  private func handleMessages() async {
    while !Task.isCancelled {
      guard session.isConnected else {
        switch stage {
        case .connected, .preparing, .playing: stage = .disconnected
        case .waiting, .disconnected, .failed: break
        }
        try? await Task.sleep(for: .milliseconds(300))
        continue
      }
      if stage == .waiting || stage == .disconnected {
        stage = .connected
        recorder = session.connectedPeer
      }

      do {
        let message = try await session.next(
          waitingFor: "録音側の指示", timeoutS: Self.waitForInstructionS
        ) { message in
          if case .prepare = message { return true }
          return message == .play
        }
        try await handle(message)
      } catch PeerLinkError.timedOut {
        // 指示が来ないのは普通のこと（位置を移している間など）。待ち続ける。
        continue
      } catch PeerLinkError.disconnected {
        stage = .disconnected
      } catch let error as PeerLinkError {
        stage = .failed(message: error.message)
      } catch is CancellationError {
        return
      } catch let error as AudioIOError {
        stage = .failed(message: UserFacingMessages.message(for: error))
        await notifyFailure("\(error)")
      } catch {
        stage = .failed(
          message: UserFacingMessages.message(forUnknown: error, while: "再生"))
        await notifyFailure("\(error)")
      }
    }
  }

  /// 1 つの指示を処理する。
  private func handle(_ message: PeerMessage) async throws {
    switch message {
    case .prepare(_, let amplitudeDbfs, let signal, let includesPreroll):
      stage = .preparing
      var parameters = signal
      parameters.amplitudeDbfs = amplitudeDbfs
      let excitation = try ExcitationSignal(parameters: parameters)
      pending = PlaybackSequence(excitation: excitation, includesPreroll: includesPreroll)
      systemVolume = await playback.systemOutputVolume
      recorder = session.connectedPeer
      try await session.send(
        .ready(
          systemVolume: systemVolume,
          device: PeerDevice(
            id: device.model, displayName: device.model, model: device.model,
            iosVersion: device.systemVersion)))
      stage = .connected

    case .play:
      guard let sequence = pending else {
        await notifyFailure("先に prepare を受け取っていません")
        return
      }
      // 録音側が録音を始める余裕をとる（spec 4.9）。
      try await Task.sleep(for: .seconds(PeerAudioIO.playDelayS))
      stage = .playing
      try await playback.play(sequence)
      playCount += 1
      stage = .connected
      try await session.send(.done)

    case .ready, .done, .failed:
      break
    }
  }

  /// 録音側へ失敗を知らせる。
  private func notifyFailure(_ reason: String) async {
    try? await session.send(.failed(reason: reason))
  }

  /// 受け取った信号（`play` で鳴らす）。
  private var pending: PlaybackSequence?

  /// 指示を待つ長さ [s]。切れていないかを確かめるために区切る。
  private static let waitForInstructionS = 300.0
}
