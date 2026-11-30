import AcousticsCore
import Foundation

/// 測定で作るファイルの名前（spec 7.2）。
///
/// 端末内は接頭辞なしで保存し、送信するときに
/// `{participation_code}_{session_id 先頭8文字}_` を付ける（spec 7.2。段階 8 で行う）。
enum MeasurementFileNames {
  /// 暗騒音（spec 4.7）。
  static let backgroundNoise = "noise.wav"

  /// 音量テスト（spec 4.8）。`attempt` は 1 始まり。
  static func volumeTest(attempt: Int) -> String { "voltest_\(attempt).wav" }

  /// テイクの生の録音。`position` は `P1` や `M1S1`、`takeNumber` は 1 始まり。
  static func recording(position: String, takeNumber: Int) -> String {
    "rec_\(position)_t\(takeNumber).wav"
  }

  /// テイクのインパルス応答（4 チャンネル）。
  static func impulseResponse(position: String, takeNumber: Int) -> String {
    "ir_\(position)_t\(takeNumber).wav"
  }

  /// 送信するときの名前（spec 7.2）。
  static func uploadName(_ name: String, participationCode: String, sessionID: UUID) -> String {
    let prefix = String(sessionID.uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
    return "\(participationCode)_\(prefix)_\(name)"
  }
}

/// 測定で作るファイルの保存（spec 7.2、8.1、16.1）。
protocol MeasurementFileStoring: Sendable {
  /// 録音を 24 bit 整数の WAV で保存し、ファイル名を返す（spec 4.1）。
  @discardableResult
  func writeRecording(_ samples: [Float], sampleRateHz: Double, name: String) throws -> String

  /// インパルス応答を 32 bit 浮動小数点の 4 チャンネル WAV で保存する（spec 7.2）。
  @discardableResult
  func writeImpulseResponses(_ set: ImpulseResponseSet, name: String) throws -> String

  /// 保存したファイルの一覧。
  func fileNames() throws -> [String]
}

/// セッションのディレクトリに保存する実装（spec 8.1）。
struct MeasurementFileStore: MeasurementFileStoring {
  /// セッションの識別子。
  let sessionID: UUID
  /// 保存先を知っている保管庫。
  let store: any SessionStore

  @discardableResult
  func writeRecording(_ samples: [Float], sampleRateHz: Double, name: String) throws -> String {
    let url = try store.directory(for: sessionID).appendingPathComponent(name)
    try WaveFile.write(
      MultichannelSignal(mono: samples, sampleRateHz: sampleRateHz), format: .int24, to: url)
    return name
  }

  @discardableResult
  func writeImpulseResponses(_ set: ImpulseResponseSet, name: String) throws -> String {
    let url = try store.directory(for: sessionID).appendingPathComponent(name)
    try WaveFile.write(set.multichannelSignal, format: .float32, to: url)
    return name
  }

  func fileNames() throws -> [String] {
    let directory = try store.directory(for: sessionID)
    let contents = try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)
    return contents.map(\.lastPathComponent).sorted()
  }
}
