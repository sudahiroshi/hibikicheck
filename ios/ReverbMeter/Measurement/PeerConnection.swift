import Foundation
import Observation

/// 2台モードの接続の面倒を見る（spec 4.9、16.1）。
///
/// 探索・接続・切断と、そのときの案内文をここに集める。接続した相手をセッションへ
/// 記録するのは測定の進行の仕事なので、ここでは**相手の情報を返すだけ**にする。
@MainActor
@Observable
final class PeerConnection {
  /// つながりを持つ本体。用意する前は `nil`。
  private(set) var session: PeerSession?
  /// 接続の失敗を伝える文面。
  private(set) var errorMessage: String?

  private let timeouts: PeerTimeouts
  private let deviceInfoProvider: any DeviceInfoProviding
  private let makeSession: @MainActor (PeerTimeouts, DeviceInformation, String) -> PeerSession

  /// 依存を指定して作る。
  init(
    timeouts: PeerTimeouts,
    deviceInfoProvider: any DeviceInfoProviding,
    makeSession: @escaping @MainActor (PeerTimeouts, DeviceInformation, String) -> PeerSession
  ) {
    self.timeouts = timeouts
    self.deviceInfoProvider = deviceInfoProvider
    self.makeSession = makeSession
  }

  /// つながっているか。
  var isConnected: Bool { session?.isConnected ?? false }

  /// 接続を用意して探索を始める。すでに用意してあれば何もしない。
  func prepare() async {
    guard session == nil else { return }
    let device = await deviceInfoProvider.current()
    let displayName = await deviceInfoProvider.displayName()
    let created = makeSession(timeouts, device, displayName)
    session = created
    do {
      try await created.start()
    } catch let error as PeerLinkError {
      errorMessage = error.message
    } catch {
      errorMessage = UserFacingMessages.message(forUnknown: error, while: "2台目の探索")
    }
  }

  /// 相手に接続する。
  ///
  /// - Returns: つながった相手。失敗したら `nil`。
  @discardableResult
  func connect(to peer: PeerDevice) async -> PeerDevice? {
    guard let session else { return nil }
    errorMessage = nil
    do {
      try await session.connect(to: peer)
      return session.connectedPeer
    } catch let error as PeerLinkError {
      errorMessage = error.message
      return nil
    } catch {
      errorMessage = UserFacingMessages.message(forUnknown: error, while: "2台目への接続")
      return nil
    }
  }

  /// 接続を終える（1台モードに切り替えた場合、画面を閉じる場合）。
  func stop() async {
    guard let session else { return }
    await session.stop()
    self.session = nil
    errorMessage = nil
  }
}
