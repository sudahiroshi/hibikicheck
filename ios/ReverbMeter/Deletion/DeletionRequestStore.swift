import Foundation

/// 削除依頼の保存（spec 11、16.1）。
///
/// セッションとは独立に残す。送信済みのセッションを端末から消したあとも、
/// 依頼の状態を確かめられるようにするため。
protocol DeletionRequestStoring: Sendable {
  /// 保存してある依頼をすべて読む。新しいものが先。
  func load() async -> [DeletionRecord]

  /// 依頼を保存する（既存の同じ `request_id` は置き換える）。
  func save(_ record: DeletionRecord) async throws

  /// すべてを置き換える。状態の問い合わせの結果をまとめて書くときに使う。
  func replaceAll(_ records: [DeletionRecord]) async throws
}

/// ファイル 1 つに保存する実装。
///
/// 依頼の件数は多くても数件なので、索引は持たず毎回まとめて読み書きする。
struct FileDeletionRequestStore: DeletionRequestStoring {
  /// 保存先のファイル。
  let fileURL: URL

  /// 既定の場所（Application Support）で作る。
  init(fileURL: URL? = nil) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      self.fileURL = (base.first ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("deletion-requests.json")
    }
  }

  func load() async -> [DeletionRecord] {
    guard let data = try? Data(contentsOf: fileURL),
      let records = try? SessionCoding.makeDecoder().decode([DeletionRecord].self, from: data)
    else { return [] }
    return records.sorted { $0.createdAt > $1.createdAt }
  }

  func save(_ record: DeletionRecord) async throws {
    var records = await load()
    if let index = records.firstIndex(where: { $0.requestID == record.requestID }) {
      records[index] = record
    } else {
      records.append(record)
    }
    try await replaceAll(records)
  }

  func replaceAll(_ records: [DeletionRecord]) async throws {
    do {
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try SessionCoding.makeEncoder().encode(records).write(to: fileURL, options: .atomic)
    } catch {
      throw SessionStoreError.ioFailed(reason: String(describing: error))
    }
  }
}
