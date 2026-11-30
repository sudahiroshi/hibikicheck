import Foundation
import MultipeerConnectivity

/// `MultipeerConnectivity` を使った端末間通信（spec 4.9）。
///
/// 録音側が探索して接続し、再生側は待ち受けて招待を受ける。役割は固定なので、
/// 1 台の録音側に 1 台の再生側だけがつながる前提にする。
///
/// 配信元の通知はいずれも専用のキューから来るので、状態は `queue` の中だけで触る。
final class MultipeerLink: NSObject, PeerLink, @unchecked Sendable {
  let role: PeerRole

  private let peerID: MCPeerID
  private let session: MCSession
  private var browser: MCNearbyServiceBrowser?
  private var advertiser: MCNearbyServiceAdvertiser?

  /// 状態を守るキュー。
  private let queue = DispatchQueue(label: "jp.reverbmeter.peer")
  private var found: [String: MCPeerID] = [:]
  private var foundInfo: [String: PeerDevice] = [:]

  let discoveredPeers: AsyncStream<[PeerDevice]>
  private let discoveredContinuation: AsyncStream<[PeerDevice]>.Continuation
  let messages: AsyncStream<PeerMessage>
  private let messageContinuation: AsyncStream<PeerMessage>.Continuation
  let connection: AsyncStream<PeerConnectionState>
  private let connectionContinuation: AsyncStream<PeerConnectionState>.Continuation

  /// 役割と自分の端末情報を指定して作る。
  init(role: PeerRole, device: DeviceInformation, displayName: String) {
    self.role = role
    // 表示名は 63 バイトまで。機種名を足すと超えることがあるので切り詰める。
    let name = String(displayName.prefix(30))
    peerID = MCPeerID(displayName: name.isEmpty ? "iPhone" : name)
    session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
    self.device = device
    (discoveredPeers, discoveredContinuation) = AsyncStream.makeStream(of: [PeerDevice].self)
    (messages, messageContinuation) = AsyncStream.makeStream(of: PeerMessage.self)
    (connection, connectionContinuation) = AsyncStream.makeStream(of: PeerConnectionState.self)
    super.init()
    session.delegate = self
  }

  deinit {
    discoveredContinuation.finish()
    messageContinuation.finish()
    connectionContinuation.finish()
    browser?.stopBrowsingForPeers()
    advertiser?.stopAdvertisingPeer()
    session.disconnect()
  }

  /// 自分の端末情報（再生側は広告に載せる）。
  private let device: DeviceInformation

  // MARK: - PeerLink

  func start() async throws {
    switch role {
    case .recorder:
      let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
      browser.delegate = self
      self.browser = browser
      browser.startBrowsingForPeers()
    case .player:
      let advertiser = MCNearbyServiceAdvertiser(
        peer: peerID,
        discoveryInfo: ["model": device.model, "ios": device.systemVersion],
        serviceType: Self.serviceType)
      advertiser.delegate = self
      self.advertiser = advertiser
      advertiser.startAdvertisingPeer()
    }
  }

  func stop() async {
    browser?.stopBrowsingForPeers()
    browser = nil
    advertiser?.stopAdvertisingPeer()
    advertiser = nil
    session.disconnect()
    queue.sync {
      found.removeAll()
      foundInfo.removeAll()
    }
  }

  func connect(to peer: PeerDevice) async throws {
    let target = queue.sync { found[peer.id] }
    guard let target, let browser else {
      throw PeerLinkError.connectionFailed(reason: "相手が見つかりません")
    }
    connectionContinuation.yield(.connecting(peer))
    browser.invitePeer(target, to: session, withContext: nil, timeout: 30)
  }

  func send(_ message: PeerMessage) async throws {
    let peers = session.connectedPeers
    guard !peers.isEmpty else { throw PeerLinkError.disconnected }
    let data = try PeerMessageCoder.encode(message)
    do {
      try session.send(data, toPeers: peers, with: .reliable)
    } catch {
      throw PeerLinkError.connectionFailed(reason: "\(error)")
    }
  }

  /// Bonjour のサービス名（`Info.plist` の `NSBonjourServices` と合わせる）。
  private static let serviceType = "reverbmeter"

  /// 見つかっている相手を流す。
  private func publishDiscovered() {
    let peers = queue.sync { Array(foundInfo.values) }
    discoveredContinuation.yield(peers.sorted { $0.displayName < $1.displayName })
  }

  /// `MCPeerID` を画面に出す形にする。
  private func device(for peerID: MCPeerID) -> PeerDevice {
    queue.sync { foundInfo[peerID.displayName] }
      ?? PeerDevice(id: peerID.displayName, displayName: peerID.displayName)
  }
}

// MARK: - MCSessionDelegate

extension MultipeerLink: MCSessionDelegate {
  func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
    switch state {
    case .connected:
      connectionContinuation.yield(.connected(device(for: peerID)))
    case .connecting:
      connectionContinuation.yield(.connecting(device(for: peerID)))
    case .notConnected:
      connectionContinuation.yield(.disconnected)
    @unknown default:
      break
    }
  }

  func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
    guard let message = try? PeerMessageCoder.decode(data) else { return }
    messageContinuation.yield(message)
  }

  func session(
    _ session: MCSession, didReceive stream: InputStream, withName streamName: String,
    fromPeer peerID: MCPeerID
  ) {}

  func session(
    _ session: MCSession, didStartReceivingResourceWithName resourceName: String,
    fromPeer peerID: MCPeerID, with progress: Progress
  ) {}

  func session(
    _ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
    fromPeer peerID: MCPeerID, at localURL: URL?, withError error: (any Error)?
  ) {}
}

// MARK: - MCNearbyServiceBrowserDelegate（録音側）

extension MultipeerLink: MCNearbyServiceBrowserDelegate {
  func browser(
    _ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
    withDiscoveryInfo info: [String: String]?
  ) {
    queue.sync {
      found[peerID.displayName] = peerID
      foundInfo[peerID.displayName] = PeerDevice(
        id: peerID.displayName, displayName: peerID.displayName,
        model: info?["model"], iosVersion: info?["ios"])
    }
    publishDiscovered()
  }

  func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
    queue.sync {
      found[peerID.displayName] = nil
      foundInfo[peerID.displayName] = nil
    }
    publishDiscovered()
  }

  func browser(
    _ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: any Error
  ) {
    connectionContinuation.yield(.disconnected)
  }
}

// MARK: - MCNearbyServiceAdvertiserDelegate（再生側）

extension MultipeerLink: MCNearbyServiceAdvertiserDelegate {
  func advertiser(
    _ advertiser: MCNearbyServiceAdvertiser,
    didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?,
    invitationHandler: @escaping (Bool, MCSession?) -> Void
  ) {
    // 役割が決まっているので、来た招待はそのまま受ける（相手は録音側しかいない）。
    invitationHandler(true, session)
  }

  func advertiser(
    _ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: any Error
  ) {
    connectionContinuation.yield(.disconnected)
  }
}
