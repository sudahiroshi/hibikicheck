import AcousticsCore
import Foundation

/// 端末間のメッセージを JSON にする（spec 4.9）。
///
/// 再生側は `prepare` に入った信号パラメータから系列を作り直すので、標本そのものは
/// 送らない（約 22 s ぶんの標本は 4 MB 近くになる）。
enum PeerMessageCoder {
  /// メッセージを送信用のデータにする。
  static func encode(_ message: PeerMessage) throws -> Data {
    try JSONEncoder().encode(Envelope(message))
  }

  /// 受け取ったデータをメッセージに戻す。
  static func decode(_ data: Data) throws -> PeerMessage {
    try JSONDecoder().decode(Envelope.self, from: data).message()
  }

  /// JSON に載せる形。
  private struct Envelope: Codable {
    var kind: Kind
    var takeID: UUID?
    var amplitudeDbfs: Double?
    var signal: SignalParameters?
    var includesPreroll: Bool?
    var systemVolume: Float?
    var device: Device?
    var reason: String?

    enum Kind: String, Codable {
      case prepare, ready, play, done, failed
    }

    /// 相手の端末（`PeerDevice` から識別子を除いたもの）。
    struct Device: Codable {
      var displayName: String
      var model: String?
      var iosVersion: String?
    }

    init(_ message: PeerMessage) {
      switch message {
      case .prepare(let takeID, let amplitudeDbfs, let signal, let includesPreroll):
        kind = .prepare
        self.takeID = takeID
        self.amplitudeDbfs = amplitudeDbfs
        self.signal = signal
        self.includesPreroll = includesPreroll
      case .ready(let systemVolume, let device):
        kind = .ready
        self.systemVolume = systemVolume
        self.device = Device(
          displayName: device.displayName, model: device.model, iosVersion: device.iosVersion)
      case .play:
        kind = .play
      case .done:
        kind = .done
      case .failed(let reason):
        kind = .failed
        self.reason = reason
      }
    }

    func message() throws -> PeerMessage {
      switch kind {
      case .prepare:
        guard let takeID, let amplitudeDbfs, let signal else {
          throw PeerLinkError.connectionFailed(reason: "prepare の中身が足りません")
        }
        return .prepare(
          takeID: takeID, amplitudeDbfs: amplitudeDbfs, signal: signal,
          includesPreroll: includesPreroll ?? false)
      case .ready:
        guard let systemVolume, let device else {
          throw PeerLinkError.connectionFailed(reason: "ready の中身が足りません")
        }
        return .ready(
          systemVolume: systemVolume,
          device: PeerDevice(
            id: device.displayName, displayName: device.displayName, model: device.model,
            iosVersion: device.iosVersion))
      case .play:
        return .play
      case .done:
        return .done
      case .failed:
        return .failed(reason: reason ?? "")
      }
    }
  }
}
