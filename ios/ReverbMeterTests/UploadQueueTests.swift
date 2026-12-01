import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 送信キュー（spec 9.2）。
@Suite("送信キュー")
struct UploadQueueTests {
  private let apiURL = URL(string: "https://example.org/exec")!

  // MARK: - 下ごしらえ

  private struct Fixture {
    let store: FileSessionStore
    let directory: URL
    let session: Session
    let transport: StubUploadTransport
    let queue: UploadQueue
    /// 送る音声ファイルの名前。
    let fileNames: [String]
  }

  /// 保存済みのセッションと、送信済みの応答を決めたキューを用意する。
  private func makeFixture(
    now: @escaping @Sendable () -> Date = { Date() },
    practice: Bool = false
  ) async throws -> Fixture {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("upload-\(UUID().uuidString)", isDirectory: true)
    let store = FileSessionStore(rootDirectory: directory)

    var session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default,
      participationCode: "ABC123", practice: practice)
    session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    session.room.name = "さくら組"
    // 結果の画面まで進んだ状態（進行状態はまだ残っている）。
    // この状態でも送信待ちに入れられることを確かめたいので、progress は nil にしない。
    try await store.save(session, progress: SessionProgress(step: .upload))

    let fileNames = ["noise.wav", "rec_P1_t1.wav"]
    let sessionDirectory = try store.directory(for: session.sessionID)
    for (index, name) in fileNames.enumerated() {
      try Data(repeating: UInt8(index + 1), count: 16)
        .write(to: sessionDirectory.appendingPathComponent(name))
    }

    let transport = StubUploadTransport()
    transport.respond(to: "uploadFile", with: #"{"status":"ok","file_id":"F1"}"#)
    transport.respond(to: "uploadSession", with: #"{"status":"ok","complete":true}"#)

    let queue = UploadQueue(
      store: store,
      client: HTTPUploadClient(apiURL: apiURL, transport: transport),
      now: now)
    return Fixture(
      store: store, directory: directory, session: session, transport: transport, queue: queue,
      fileNames: fileNames)
  }

  // MARK: - 正常系

  @Test("WAV を1つずつ送ってから session.json を送る（spec 9.2）")
  func sendsFilesThenSession() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    #expect(fixture.transport.actions == ["uploadFile", "uploadFile", "uploadSession"])

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.state == .completed)
    #expect(record.completedAt != nil)
    #expect(record.files.allSatisfy { $0.isSent })
  }

  @Test("送信名には参加コードとセッション ID の先頭が付く（spec 7.2）")
  func prefixesUploadNames() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let prefix = String(
      fixture.session.sessionID.uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
    let names = fixture.transport.requests
      .filter { $0["action"] as? String == "uploadFile" }
      .compactMap { $0["file_name"] as? String }
    #expect(names == ["ABC123_\(prefix)_noise.wav", "ABC123_\(prefix)_rec_P1_t1.wav"])

    // uploadSession の files にも同じ名前を載せる（サーバーの complete 判定に使う）。
    let sessionRequest = try #require(
      fixture.transport.requests.first { $0["action"] as? String == "uploadSession" })
    #expect(sessionRequest["files"] as? [String] == names)
  }

  @Test("部屋の情報を uploadFile に載せる（spec 9.3）")
  func includesRoomInformation() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let request = try #require(fixture.transport.requests.first)
    #expect(request["room_id"] as? String == fixture.session.room.roomID.uuidString)
    #expect(request["room_name"] as? String == "さくら組")
  }

  @Test("duplicate も成功として扱う（spec 9.2）")
  func treatsDuplicateAsSent() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    fixture.transport.respond(to: "uploadFile", with: #"{"status":"duplicate","file_id":"F1"}"#)

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.state == .completed)
  }

  @Test("練習モードは送信待ちに入れない（spec 6.14）")
  func skipsPracticeSessions() async throws {
    let fixture = try await makeFixture(practice: true)
    defer { try? FileManager.default.removeItem(at: fixture.directory) }

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)

    let record = try await fixture.store.uploadRecord(for: fixture.session.sessionID)
    #expect(record == nil)
    #expect(fixture.transport.actions.isEmpty)
  }

  // MARK: - 失敗と再試行

  @Test("通信に失敗したら次の試行時刻を決めて止まる（spec 9.2）")
  func backsOffOnTransportFailure() async throws {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let fixture = try await makeFixture(now: { start })
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    fixture.transport.fail("uploadFile", with: UploadError.transport(reason: "圏外"))

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.state == .pending)
    #expect(record.attempt == 1)
    #expect(record.nextAttemptAt == start.addingTimeInterval(30))
    #expect(record.failure == nil)
    #expect(record.completedAt == nil)
  }

  @Test("次の試行時刻の前は送らない")
  func waitsUntilNextAttempt() async throws {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let fixture = try await makeFixture(now: { start })
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    fixture.transport.fail("uploadFile", with: UploadError.transport(reason: "圏外"))

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()
    let afterFirst = fixture.transport.actions.count

    // 時計を進めないまま呼んでも送らない。
    _ = await fixture.queue.runOnce()
    #expect(fixture.transport.actions.count == afterFirst)
  }

  @Test("参加コードが無効なら自動の再試行を止める（spec 6.2）")
  func stopsRetryingOnInvalidCode() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    fixture.transport.respond(
      to: "uploadFile",
      with: #"{"status":"error","error_code":"invalid_code","message":"参加コードが無効です"}"#)

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.failure == .invalidCode)
    #expect(record.nextAttemptAt == nil)

    // もう一度呼んでも送らない。
    let before = fixture.transport.actions.count
    _ = await fixture.queue.runOnce()
    #expect(fixture.transport.actions.count == before)
  }

  @Test("通信が戻れば続きから送れる。upload_id は変えない（spec 9.2）")
  func resumesWithSameUploadIDs() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    // 1つ目は通し、2つ目で切れる。
    fixture.transport.respond(
      to: "uploadFile",
      with: [#"{"status":"ok","file_id":"F1"}"#])
    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    fixture.transport.fail("uploadFile", with: UploadError.transport(reason: "圏外"))
    _ = await fixture.queue.runOnce()

    let interrupted = try #require(
      try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(interrupted.state == .pending)
    let uploadIDs = interrupted.files.map(\.uploadID)

    // 時計を進めずに済むよう、記録から待ち時間を外して再開する。
    var resumed = interrupted
    resumed.nextAttemptAt = nil
    try await fixture.store.saveUploadRecord(resumed, for: fixture.session.sessionID)
    fixture.transport.stopFailing("uploadFile")
    _ = await fixture.queue.runOnce()

    let finished = try #require(
      try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(finished.state == .completed)
    #expect(finished.files.map(\.uploadID) == uploadIDs)
  }

  @Test("サーバーが complete: false を返したら送り直す")
  func resendsWhenServerIsMissingFiles() async throws {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let fixture = try await makeFixture(now: { start })
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    fixture.transport.respond(to: "uploadSession", with: #"{"status":"ok","complete":false}"#)

    await fixture.queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await fixture.queue.runOnce()

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.state == .pending)
    #expect(record.files.allSatisfy { !$0.isSent })
    #expect(record.nextAttemptAt == start.addingTimeInterval(30))
  }

  @Test("送信先が未設定なら送らずに待つ（spec 9.1）")
  func waitsWhenAPIURLIsMissing() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let queue = UploadQueue(store: fixture.store, client: NeverUploadClient())

    await queue.enqueue(fixture.session, fileNames: fixture.fileNames)
    _ = await queue.runOnce()

    let record = try #require(try await fixture.store.uploadRecord(for: fixture.session.sessionID))
    #expect(record.state == .pending)
    #expect(record.failure == nil)
  }

  // MARK: - バックオフ

  @Test("再試行の間隔は 30 s から倍々で、1 時間で頭打ちになる（spec 9.2）")
  func backoffGrowsAndIsCapped() {
    let backoff = UploadBackoff()
    #expect(backoff.delayS(attempt: 1) == 30)
    #expect(backoff.delayS(attempt: 2) == 60)
    #expect(backoff.delayS(attempt: 3) == 120)
    #expect(backoff.delayS(attempt: 10) == 3600)
    #expect(backoff.delayS(attempt: 100) == 3600)
  }
}
