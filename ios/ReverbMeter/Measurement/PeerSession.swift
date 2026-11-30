import Foundation
import Observation

/// 2台モードの接続の管理（spec 4.9）。
///
/// `PeerLink` の流れを1か所で受けて、画面に出す状態と「次に来る特定のメッセージを待つ」
/// 操作に変える。待ち受けを分散させると取りこぼすので、受信はここだけで行う。
@MainActor
@Observable
final class PeerSession {
  /// 接続の状態。
  private(set) var state: PeerConnectionState = .idle
  /// 見つかっている相手（録音側で表示する）。
  private(set) var peers: [PeerDevice] = []
  /// つながっている相手（spec 7.3 の `devices.player`）。
  private(set) var connectedPeer: PeerDevice?
  /// 相手のシステム音量（spec 4.8）。
  private(set) var peerVolume: Float = 1.0

  /// 自分の役割。
  var role: PeerRole { link.role }

  /// つながっているか。
  var isConnected: Bool {
    if case .connected = state { return true }
    return false
  }

  private let link: any PeerLink
  private let timeouts: PeerTimeouts
  private var tasks: [Task<Void, Never>] = []
  /// 受け取ったメッセージ（待ち手が取りにくるまで溜めておく）。
  private var inbox: [PeerMessage] = []

  /// 通信の実装と待ち時間を指定して作る。
  init(link: any PeerLink, timeouts: PeerTimeouts = PeerTimeouts()) {
    self.link = link
    self.timeouts = timeouts
  }

  /// 探索または待ち受けを始め、流れの監視を始める。
  func start() async throws {
    guard tasks.isEmpty else { return }
    tasks.append(
      Task { [weak self, link] in
        for await peers in link.discoveredPeers {
          guard let self else { return }
          self.peers = peers
        }
      })
    tasks.append(
      Task { [weak self, link] in
        for await state in link.connection {
          guard let self else { return }
          self.apply(state)
        }
      })
    tasks.append(
      Task { [weak self, link] in
        for await message in link.messages {
          guard let self else { return }
          self.deliver(message)
        }
      })
    try await link.start()
  }

  /// 接続を終える。
  func stop() async {
    for task in tasks { task.cancel() }
    tasks.removeAll()
    inbox.removeAll()
    await link.stop()
    state = .idle
    connectedPeer = nil
    peers = []
  }

  /// 相手に接続する（録音側）。つながるまで待つ。
  func connect(to peer: PeerDevice) async throws {
    try await link.connect(to: peer)
    let deadline = Date().addingTimeInterval(timeouts.connectS)
    while Date() < deadline {
      if isConnected { return }
      try await Task.sleep(for: .milliseconds(200))
    }
    throw PeerLinkError.timedOut(waitingFor: "接続")
  }

  /// メッセージを送る。
  func send(_ message: PeerMessage) async throws {
    try await link.send(message)
  }

  /// 条件に合うメッセージが来るまで待つ。
  ///
  /// 受信は `deliver` が一手に引き受け、ここは溜まった箱を見にいくだけにする。
  /// メッセージは数秒に 1 通なので、短い間隔で見にいけば十分で、継続の受け渡しを
  /// 自前で扱うより間違いが起きにくい。
  ///
  /// - Parameters:
  ///   - waitingFor: 待っているものの名前（時間切れの文面に使う）。
  ///   - timeoutS: 待つ長さ [s]。
  func next(
    waitingFor: String, timeoutS: Double, matching predicate: (PeerMessage) -> Bool
  ) async throws -> PeerMessage {
    let deadline = Date().addingTimeInterval(timeoutS)
    while true {
      // 相手が処理できなかった場合は、待っているものが来ることはない。
      if let index = inbox.firstIndex(where: {
        if case .failed = $0 { return true } else { return false }
      }), case .failed(let reason) = inbox.remove(at: index) {
        throw PeerLinkError.remoteFailure(reason: reason)
      }
      if let index = inbox.firstIndex(where: predicate) {
        return inbox.remove(at: index)
      }
      guard isConnected else { throw PeerLinkError.disconnected }
      guard Date() < deadline else { throw PeerLinkError.timedOut(waitingFor: waitingFor) }
      try await Task.sleep(for: .milliseconds(Self.pollIntervalMs))
    }
  }

  /// 溜まった箱を見にいく間隔 [ms]。
  private static let pollIntervalMs = 50

  // MARK: - 受信

  /// 接続の状態を反映する。
  private func apply(_ state: PeerConnectionState) {
    self.state = state
    if case .connected(let peer) = state {
      connectedPeer = peer
    }
  }

  /// 受け取ったメッセージを溜める。
  private func deliver(_ message: PeerMessage) {
    if case .ready(let volume, let device) = message {
      peerVolume = volume
      // 機種情報は広告より `ready` の方が確かなので上書きする（spec 4.9）。
      connectedPeer = device
    }
    inbox.append(message)
    // 取りこぼしても古いものがたまらないようにする。
    if inbox.count > Self.inboxLimit { inbox.removeFirst() }
  }

  /// 溜めておくメッセージの上限。
  private static let inboxLimit = 32
}
