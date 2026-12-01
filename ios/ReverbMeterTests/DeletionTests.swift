import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 削除依頼（spec 11）。
@Suite("削除依頼")
@MainActor
struct DeletionTests {
  private let apiURL = URL(string: "https://example.org/exec")!

  // MARK: - 下ごしらえ

  private struct Fixture {
    let sessionStore: FileSessionStore
    let directory: URL
    let requestStore: FileDeletionRequestStore
    let transport: StubUploadTransport
    let center: DeletionCenter
  }

  private func makeFixture() -> Fixture {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("deletion-\(UUID().uuidString)", isDirectory: true)
    let transport = StubUploadTransport()
    transport.respond(
      to: "requestDeletion", with: #"{"status":"ok","received_at":"2026-12-01T14:36:48+09:00"}"#)
    transport.respond(to: "getDeletionStatus", with: #"{"status":"ok","statuses":{}}"#)
    return Fixture(
      sessionStore: FileSessionStore(rootDirectory: directory),
      directory: directory,
      requestStore: FileDeletionRequestStore(
        fileURL: directory.appendingPathComponent("deletion-requests.json")),
      transport: transport,
      center: DeletionCenter(
        store: FileDeletionRequestStore(
          fileURL: directory.appendingPathComponent("deletion-requests.json")),
        client: HTTPUploadClient(apiURL: apiURL, transport: transport)))
  }

  /// 送信済みのセッションを 1 件作る。
  @discardableResult
  private func addSession(
    to fixture: Fixture, code: String = "ABC123", roomName: String = "さくら組",
    uploaded: Bool = true
  ) async throws -> Session {
    var session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, participationCode: code)
    session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    session.room.name = roomName
    try await fixture.sessionStore.save(session, progress: nil)
    var record = UploadRecord(
      fileNames: ["noise.wav"], participationCode: code, sessionID: session.sessionID)
    if uploaded { record.recordSuccess(at: Date()) }
    try await fixture.sessionStore.saveUploadRecord(record, for: session.sessionID)
    return session
  }

  // MARK: - 送信

  @Test("依頼を出すと台帳へ送られ、受付済みになる（spec 11）")
  func submitsRequest() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)

    await fixture.center.start()
    await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: "確認")

    let record = try #require(fixture.center.records.first)
    #expect(record.receivedAt != nil)
    #expect(record.state == .received)
    #expect(record.statusText == "受付済み")

    let sent = try #require(fixture.transport.requests.first)
    #expect(sent["scope"] as? String == "session")
    #expect(sent["session_ids"] as? [String] == [session.sessionID.uuidString])
    #expect(sent["reason"] as? String == "確認")
  }

  @Test("オフラインでも依頼は端末に残り、通信が戻ったら送られる（spec 11）")
  func keepsRequestWhileOffline() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)
    fixture.transport.fail("requestDeletion", with: UploadError.transport(reason: "圏外"))

    await fixture.center.start()
    await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: nil)

    let pending = try #require(fixture.center.records.first)
    #expect(pending.isPending)
    #expect(pending.statusText == "送信待ち")
    let requestID = pending.requestID

    // 通信が戻って送り直す。request_id は変わらない（spec 10.3 の重複判定の前提）。
    fixture.transport.stopFailing("requestDeletion")
    await fixture.center.flushPending()

    let sent = try #require(fixture.center.records.first)
    #expect(!sent.isPending)
    #expect(sent.requestID == requestID)
  }

  @Test("参加コードが無効なら再試行を止めて知らせる")
  func stopsOnInvalidCode() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)
    fixture.transport.respond(
      to: "requestDeletion",
      with: #"{"status":"error","error_code":"invalid_code","message":"参加コードが無効です"}"#)

    await fixture.center.start()
    await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: nil)

    let record = try #require(fixture.center.records.first)
    #expect(record.failure == .invalidCode)
    #expect(!record.isPending)

    let before = fixture.transport.actions.count
    await fixture.center.flushPending()
    #expect(fixture.transport.actions.count == before)
  }

  @Test("「対応済み」にするとアプリに反映される（plan 段階 9 の完了条件）")
  func reflectsHandledStatus() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)

    await fixture.center.start()
    let record = await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: nil)
    #expect(fixture.center.records.first?.statusText == "受付済み")

    // 研究者がシートを「対応済み」に書き換えた状態にする。
    fixture.transport.respond(
      to: "getDeletionStatus",
      with: #"{"status":"ok","statuses":{"\#(record.requestID.uuidString)":"handled"}}"#)
    await fixture.center.refreshStatuses()

    let updated = try #require(fixture.center.records.first)
    #expect(updated.state == .handled)
    #expect(updated.statusText == "対応済み")
  }

  @Test("状態を確かめられなくても前回の状態が残る")
  func keepsLastKnownStatus() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)

    await fixture.center.start()
    await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: nil)
    fixture.transport.fail("getDeletionStatus", with: UploadError.transport(reason: "圏外"))
    await fixture.center.refreshStatuses()

    #expect(fixture.center.records.first?.state == .received)
  }

  // MARK: - 対象の範囲

  @Test("施設全体の依頼は、その参加コードのすべての測定にかかる")
  func facilityScopeCoversAllSessions() {
    let record = DeletionRecord(
      code: "ABC123", scope: .facility, sessionIDs: [], reason: nil)
    #expect(record.covers(sessionID: UUID(), participationCode: "ABC123"))
    #expect(!record.covers(sessionID: UUID(), participationCode: "XYZ789"))
  }

  @Test("選んだ測定の依頼は、その測定にだけかかる")
  func sessionScopeCoversOnlySelected() {
    let target = UUID()
    let record = DeletionRecord(
      code: "ABC123", scope: .session, sessionIDs: [target], reason: nil)
    #expect(record.covers(sessionID: target, participationCode: "ABC123"))
    #expect(!record.covers(sessionID: UUID(), participationCode: "ABC123"))
  }

  // MARK: - 画面の状態

  @Test("一覧には送信済みのものだけを出し、未送信は端末から削除に回す")
  func separatesSentAndUnsent() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    try await addSession(to: fixture, roomName: "送信済み", uploaded: true)
    let unsent = try await addSession(to: fixture, roomName: "未送信", uploaded: false)

    let model = DeletionRequestModel(store: fixture.sessionStore, center: fixture.center)
    await model.load()

    #expect(model.sentSessions.map(\.roomName) == ["送信済み"])
    #expect(model.unsentSessions.map(\.roomName) == ["未送信"])

    await model.discardLocally(unsent.sessionID)
    #expect(model.unsentSessions.isEmpty)
  }

  @Test("施設全体の依頼は参加コードを再入力しないと送れない（todo.md 段階 9）")
  func facilityScopeRequiresCodeConfirmation() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    try await addSession(to: fixture)

    let model = DeletionRequestModel(store: fixture.sessionStore, center: fixture.center)
    await model.load()
    model.target = .facility
    #expect(model.facilityCode == "ABC123")
    #expect(!model.canSubmit)

    model.confirmationCode = "XYZ789"
    #expect(!model.canSubmit)

    model.confirmationCode = "abc123"  // 大文字小文字は問わない
    #expect(model.canSubmit)
  }

  @Test("参加コードが複数あれば、コードごとに 1 件ずつ依頼を出す")
  func splitsRequestsByCode() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let first = try await addSession(to: fixture, code: "ABC123", roomName: "さくら組")
    let second = try await addSession(to: fixture, code: "XYZ789", roomName: "もも組")

    await fixture.center.start()
    let model = DeletionRequestModel(store: fixture.sessionStore, center: fixture.center)
    await model.load()
    model.toggle(first.sessionID)
    model.toggle(second.sessionID)
    await model.submit()

    #expect(fixture.center.records.count == 2)
    #expect(Set(fixture.center.records.map(\.code)) == ["ABC123", "XYZ789"])
  }

  @Test("何も選ばなければ送れない")
  func requiresSelection() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    try await addSession(to: fixture)

    let model = DeletionRequestModel(store: fixture.sessionStore, center: fixture.center)
    await model.load()
    #expect(!model.canSubmit)
  }

  // MARK: - 保存

  @Test("依頼は端末に残り、起動し直しても読み戻せる")
  func persistsAcrossLaunches() async throws {
    let fixture = makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let session = try await addSession(to: fixture)

    await fixture.center.start()
    await fixture.center.submit(
      code: "ABC123", scope: .session, sessionIDs: [session.sessionID], reason: "確認")

    // 別の DeletionCenter（＝アプリの再起動）から読む。
    let reopened = DeletionCenter(
      store: fixture.requestStore,
      client: HTTPUploadClient(apiURL: apiURL, transport: fixture.transport))
    await reopened.start()

    let record = try #require(reopened.records.first)
    #expect(record.code == "ABC123")
    #expect(record.reason == "確認")
    #expect(record.receivedAt != nil)
  }
}
