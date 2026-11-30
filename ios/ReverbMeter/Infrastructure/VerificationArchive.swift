import AcousticsCore
import Foundation

/// 検証データを ZIP にまとめる（spec 15.3）。
///
/// 外部ライブラリを使わず、`NSFileCoordinator` の `.forUploading` でディレクトリを
/// ZIP 化する（spec 12）。作られた ZIP は読み取りの処理を抜けると消えるため、
/// その場で保存先へ複製する。
enum VerificationArchive {
  /// 検証データを ZIP にして、そのファイルの場所を返す。
  ///
  /// - Parameters:
  ///   - bundle: 書き出す内容。
  ///   - name: ZIP の名前（拡張子を除く）。
  ///   - directory: 作業と出力に使うディレクトリ。
  static func makeZip(
    bundle: VerificationBundle, named name: String, in directory: URL
  ) throws -> URL {
    let fileManager = FileManager.default
    let folder = directory.appendingPathComponent(name, isDirectory: true)
    if fileManager.fileExists(atPath: folder.path) {
      try fileManager.removeItem(at: folder)
    }
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    try bundle.write(to: folder)

    let destination = directory.appendingPathComponent("\(name).zip")
    if fileManager.fileExists(atPath: destination.path) {
      try fileManager.removeItem(at: destination)
    }

    var coordinatorError: NSError?
    var copyError: Error?
    NSFileCoordinator().coordinate(
      readingItemAt: folder, options: [.forUploading], error: &coordinatorError
    ) { temporaryZip in
      do {
        try fileManager.copyItem(at: temporaryZip, to: destination)
      } catch {
        copyError = error
      }
    }
    if let coordinatorError {
      throw AcousticsError.audioFileIO(
        path: folder.path, reason: "ZIP を作れません: \(coordinatorError)")
    }
    if let copyError {
      throw AcousticsError.audioFileIO(
        path: destination.path, reason: "ZIP を保存できません: \(copyError)")
    }

    // 展開前のディレクトリは残さない。
    try? fileManager.removeItem(at: folder)
    return destination
  }
}
