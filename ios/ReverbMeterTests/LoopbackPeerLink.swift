import Foundation

@testable import ReverbMeter

/// テスト用の端末間通信（spec 16.1）。
///
/// 2 つを直結して、電波を使わずに spec 4.9 の手順を確かめる。
/// 呼び出しはすべてメインアクタから来るので、排他は行わない。
final class LoopbackPeerLink: PeerLink, @unchecked Sendable {
  let role: PeerRole
  /// 自分を表す情報（相手の一覧に出る）。
  let me: PeerDevice

  let discoveredPeers: AsyncStream<[PeerDevice]>
  private let discoveredContinuation: AsyncStream<[PeerDevice]>.Continuation
  let messages: AsyncStream<PeerMessage>
  private let messageContinuation: AsyncStream<PeerMessage>.Continuation
  let connection: AsyncStream<PeerConnectionState>
  private let connectionContinuation: AsyncStream<PeerConnectionState>.Continuation

  private var partner: LoopbackPeerLink?
  private var isConnected = false
  /// 送ったメッセージ（手順の確認に使う）。
  private(set) var sent: [PeerMessage] = []

  init(role: PeerRole, me: PeerDevice) {
    self.role = role
    self.me = me
    (discoveredPeers, discoveredContinuation) = AsyncStream.makeStream(of: [PeerDevice].self)
    (messages, messageContinuation) = AsyncStream.makeStream(of: PeerMessage.self)
    (connection, connectionContinuation) = AsyncStream.makeStream(of: PeerConnectionState.self)
  }

  deinit {
    discoveredContinuation.finish()
    messageContinuation.finish()
    connectionContinuation.finish()
  }

  /// 2 つを直結する。
  static func pair(recorder: LoopbackPeerLink, player: LoopbackPeerLink) {
    recorder.partner = player
    player.partner = recorder
  }

  func start() async throws {
    guard role == .recorder, let partner else { return }
    discoveredContinuation.yield([partner.me])
  }

  func stop() async {
    guard isConnected else { return }
    simulateDisconnection()
  }

  func connect(to peer: PeerDevice) async throws {
    guard let partner, peer.id == partner.me.id else {
      throw PeerLinkError.connectionFailed(reason: "相手が見つかりません")
    }
    isConnected = true
    partner.isConnected = true
    connectionContinuation.yield(.connected(partner.me))
    partner.connectionContinuation.yield(.connected(me))
  }

  func send(_ message: PeerMessage) async throws {
    guard isConnected, let partner else { throw PeerLinkError.disconnected }
    sent.append(message)
    // 実際の通信と同じく、相手には遅れて届く。
    partner.messageContinuation.yield(message)
  }

  /// 接続が切れたことにする（spec 4.9 の確認に使う）。
  func simulateDisconnection() {
    isConnected = false
    partner?.isConnected = false
    connectionContinuation.yield(.disconnected)
    partner?.connectionContinuation.yield(.disconnected)
  }
}

/// テスト用の再生側の音声出力。
final class MockAudioPlayback: AudioPlayback, @unchecked Sendable {
  /// `systemOutputVolume` が返す値。
  var volume: Float = 1.0
  /// 鳴らした系列。
  private(set) var played: [PlaybackSequence] = []
  /// `play` で投げるエラー。
  var playError: (any Error)?
  /// 鳴らすのにかける時間 [s]。
  var durationS: Double = 0

  func prepare() async throws {}

  func play(_ sequence: PlaybackSequence) async throws {
    if let playError { throw playError }
    played.append(sequence)
    if durationS > 0 { try await Task.sleep(for: .seconds(durationS)) }
  }

  var systemOutputVolume: Float {
    get async { volume }
  }
}
