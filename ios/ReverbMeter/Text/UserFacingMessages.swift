import Foundation
import os

/// 失敗を利用者向けの文面にする（spec 16.1：変換は表示層で行う）。
///
/// **技術的な内容を画面に出さない。**保育士さんが読んで次に何をすればよいか分かる
/// 文面だけを返し、原因の詳細は記録に残す。
enum UserFacingMessages {
  private static let logger = Logger(subsystem: "ReverbMeter", category: "error")

  /// 音声入出力の失敗（spec 4.1、4.10）。
  static func message(for error: AudioIOError) -> String {
    switch error {
    case .microphonePermissionDenied:
      return "マイクの使用が許可されていません。設定アプリで許可してください。"
    case .formatUnavailable(let description):
      // 原因は端末やほかのアプリの状態によるので、利用者にできることだけを伝える。
      record("録音の形式を用意できません", detail: description)
      return "録音を始められませんでした。ほかのアプリで音を使っていないか確かめて、"
        + "もう一度お試しください。"
    case .interrupted:
      return "測定が中断されました。もう一度お試しください。"
    }
  }

  /// 2台モードの接続の失敗（spec 4.9）。
  static func message(for error: PeerLinkError) -> String {
    error.message
  }

  /// 種類の分からない失敗。
  ///
  /// - Parameters:
  ///   - error: 起きた失敗。内容は記録にだけ残す。
  ///   - what: 何をしようとしていたか（「測定」「保存」など）。
  static func message(forUnknown error: any Error, while what: String) -> String {
    record("\(what)に失敗しました", detail: String(describing: error))
    return "\(what)できませんでした。もう一度お試しください。"
  }

  /// 原因を記録に残す。画面には出さない。
  private static func record(_ summary: String, detail: String) {
    logger.error("\(summary, privacy: .public): \(detail, privacy: .public)")
  }
}
