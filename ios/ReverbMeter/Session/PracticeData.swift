import Foundation

/// 練習モードの一時データ（spec 6.14）。
///
/// 練習で測ったものは端末に残さないので、Application Support ではなく一時ディレクトリに置き、
/// 終了時に消す。測定の進行から切り離しておき、起動直後の後片付けからも使えるようにする。
enum PracticeData {
  /// 一時ディレクトリの接頭辞。
  static let directoryPrefix = "practice-"

  /// 練習モードの保存先。
  static func directory(for sessionID: UUID) -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("\(directoryPrefix)\(sessionID.uuidString)", isDirectory: true)
  }

  /// このセッションの練習データを消す。
  static func remove(sessionID: UUID) {
    try? FileManager.default.removeItem(at: directory(for: sessionID))
  }

  /// 残っている練習データをすべて消す。
  ///
  /// 測定の途中でアプリが終わると終了時の破棄が間に合わないので、次の起動で片付ける。
  static func removeAll() {
    let manager = FileManager.default
    let contents =
      (try? manager.contentsOfDirectory(
        at: manager.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
    for url in contents where url.lastPathComponent.hasPrefix(directoryPrefix) {
      try? manager.removeItem(at: url)
    }
  }
}
