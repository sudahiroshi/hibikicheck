import AcousticsCore
import Foundation

/// 2台モードの端末間通信（spec 4.9、16.1）。
///
/// `MultipeerConnectivity` で2台を直接つなぐ。インターネット接続は使わない。
/// テストでは実装を差し替えて、電波を使わずに手順を確かめる。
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

  /// 接続の状態。
  var connection: AsyncStream<PeerConnectionState> { get }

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

/// 接続の状態（spec 4.9）。
enum PeerConnectionState: Equatable, Sendable {
  /// まだつながっていない。
  case idle
  /// 接続中。
  case connecting(PeerDevice)
  /// つながっている。
  case connected(PeerDevice)
  /// 切れた（測定中なら、そのテイクを中止して再測定する）。
  case disconnected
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
  ///
  /// 再生側はこのパラメータから系列を作り直す。標本そのものは送らない。
  case prepare(
    takeID: UUID, amplitudeDbfs: Double, signal: SignalParameters, includesPreroll: Bool)
  /// 再生側 → 録音側：準備ができた。システム音量と機種情報を返す。
  case ready(systemVolume: Float, device: PeerDevice)
  /// 録音側 → 再生側：再生を始める（受信から 1.0 s 後に再生）。
  case play
  /// 再生側 → 録音側：再生が終わった。
  case done
  /// どちらか → 相手：処理できなかった。
  case failed(reason: String)
}

/// 端末間通信の失敗（spec 4.9。接続が切れたテイクは中止して再測定する）。
enum PeerLinkError: Error, Equatable {
  /// ローカルネットワークの使用が許可されていない。
  case localNetworkPermissionDenied
  /// 接続できなかった。
  case connectionFailed(reason: String)
  /// 測定中に接続が切れた。
  case disconnected
  /// 相手からの返事が来ない。
  case timedOut(waitingFor: String)
  /// 相手が処理できなかった。
  case remoteFailure(reason: String)
}

extension PeerLinkError {
  /// 画面に出す文面（spec 16.1：変換は表示層で行う）。
  var message: String {
    switch self {
    case .localNetworkPermissionDenied:
      "ローカルネットワークの使用が許可されていません。設定アプリで許可してください。"
    case .connectionFailed(let reason):
      "2台目につなげませんでした。(\(reason))"
    case .disconnected:
      "2台目との接続が切れました。もう一度つないで測り直してください。"
    case .timedOut(let waitingFor):
      "2台目からの応答がありません（\(waitingFor)）。接続を確かめてください。"
    case .remoteFailure(let reason):
      "2台目で問題が起きました。(\(reason))"
    }
  }
}

/// 2台モードで使う待ち時間（spec 4.9。spec に定めがないためここで決める）。
struct PeerTimeouts: Equatable, Sendable {
  /// 接続が成立するまで待つ長さ [s]。
  var connectS: Double
  /// `ready` を待つ長さ [s]。
  var readyS: Double
  /// `done` を待つ、再生に要する長さへの上乗せ [s]。
  var doneMarginS: Double

  /// 各項目を指定して作る。
  init(connectS: Double = 30, readyS: Double = 10, doneMarginS: Double = 10) {
    self.connectS = connectS
    self.readyS = readyS
    self.doneMarginS = doneMarginS
  }
}

extension PeerTimeouts: Codable {
  private enum CodingKeys: String, CodingKey {
    case connectS = "connect_s"
    case readyS = "ready_s"
    case doneMarginS = "done_margin_s"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = PeerTimeouts()
    self.init(
      connectS: try container.decodeIfPresent(Double.self, forKey: .connectS) ?? fallback.connectS,
      readyS: try container.decodeIfPresent(Double.self, forKey: .readyS) ?? fallback.readyS,
      doneMarginS: try container.decodeIfPresent(Double.self, forKey: .doneMarginS)
        ?? fallback.doneMarginS)
  }
}
