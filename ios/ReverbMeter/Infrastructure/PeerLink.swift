import Foundation

/// 2台モードの端末間通信（spec 4.9、16.1）。
///
/// 実装は段階 6 で `MultipeerConnectivity` を使って作る。インターネット接続は使わない。
protocol PeerLink: Sendable {
  /// 自分の役割。
  var role: PeerRole { get }

  /// 探索（録音側）または待ち受け（再生側）を始める。
  func start() async throws

  /// 探索・接続を終える。
  func stop() async

  /// 見つかっている相手の一覧（録音側で表示する）。
  var discoveredPeers: AsyncStream<[PeerDevice]> { get }

  /// 相手に接続する（録音側から行う）。
  func connect(to peer: PeerDevice) async throws

  /// メッセージを送る。
  func send(_ message: PeerMessage) async throws

  /// 受け取ったメッセージ。
  var messages: AsyncStream<PeerMessage> { get }
}

/// 2台モードでの役割（spec 4.9）。録音側が操作の主体になる。
enum PeerRole: String, Equatable, Sendable {
  case recorder
  case player
}

/// 接続できる相手。
struct PeerDevice: Equatable, Sendable, Identifiable {
  var id: String
  /// 画面に出す名前。
  var displayName: String
  /// 機種名（spec 4.9。録音側が記録する）。
  var model: String?
  /// iOS のバージョン。
  var iosVersion: String?
}

/// 端末間でやり取りするメッセージ（spec 4.9）。
enum PeerMessage: Equatable, Sendable {
  /// 録音側 → 再生側：信号パラメータ、デジタル振幅、テイク ID を渡す。
  case prepare(takeID: UUID, amplitudeDbfs: Double, signalJSON: Data)
  /// 再生側 → 録音側：準備ができた。システム音量と機種情報を返す。
  case ready(systemVolume: Float, device: PeerDevice)
  /// 録音側 → 再生側：再生を始める（受信から 1.0 s 後に再生）。
  case play
  /// 再生側 → 録音側：再生が終わった。
  case done
}

/// 端末間通信の失敗（spec 4.9。接続が切れたテイクは中止して再測定する）。
enum PeerLinkError: Error, Equatable {
  /// ローカルネットワークの使用が許可されていない。
  case localNetworkPermissionDenied
  /// 接続できなかった。
  case connectionFailed(reason: String)
  /// 測定中に接続が切れた。
  case disconnected
}
