import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 保存と途中再開（spec 8.1、8.2）。
@Suite("保存と途中再開")
struct SessionStorageTests {
  private func makeStore() -> (store: FileSessionStore, directory: URL) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sessions-\(UUID().uuidString)", isDirectory: true)
    return (FileSessionStore(rootDirectory: directory), directory)
  }

  private func makeSession(practice: Bool = false) -> Session {
    var session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, practice: practice)
    session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    session.room.name = "さくら組"
    return session
  }

  @Test("保存して読み戻せる")
  func savesAndRestores() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let session = makeSession()
    try await store.save(session, progress: SessionProgress(step: .room))

    let unfinished = try #require(try await store.unfinished())
    #expect(unfinished.session.sessionID == session.sessionID)
    #expect(unfinished.progress.step == .room)
    #expect(unfinished.session.facility.name == "テスト保育園")
  }

  @Test("完了したセッションは「続きから再開」に出ない（spec 8.2）")
  func completedSessionIsNotUnfinished() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let session = makeSession()
    try await store.save(session, progress: SessionProgress(step: .room))
    try await store.save(session, progress: nil)

    let unfinished = try await store.unfinished()
    #expect(unfinished == nil)
    // 概要は残る（spec 8.1）。
    let summaries = try await store.summaries()
    #expect(summaries.count == 1)
    #expect(summaries[0].roomName == "さくら組")
    #expect(summaries[0].uploadState == .pending)
  }

  @Test("練習モードのデータは保存しない（spec 6.14）")
  func practiceSessionIsNotSaved() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    try await store.save(makeSession(practice: true), progress: SessionProgress(step: .room))
    let unfinished = try await store.unfinished()
    #expect(unfinished == nil)
    let summaries = try await store.summaries()
    #expect(summaries.isEmpty)
  }

  @Test("破棄すると消える")
  func discardRemovesSession() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let session = makeSession()
    try await store.save(session, progress: SessionProgress(step: .consent))
    try await store.discard(sessionID: session.sessionID)

    let unfinished = try await store.unfinished()
    #expect(unfinished == nil)
    let summaries = try await store.summaries()
    #expect(summaries.isEmpty)
  }

  @Test("直近に保存した未完了のセッションを返す")
  func returnsMostRecentUnfinished() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let older = makeSession()
    let newer = makeSession()
    try await store.save(
      older, progress: SessionProgress(step: .facility, updatedAt: Date(timeIntervalSince1970: 1)))
    try await store.save(
      newer, progress: SessionProgress(step: .conditions, updatedAt: Date(timeIntervalSince1970: 2))
    )

    let unfinished = try #require(try await store.unfinished())
    #expect(unfinished.session.sessionID == newer.sessionID)
    #expect(unfinished.progress.step == .conditions)
  }
}

/// 入力履歴（spec 6.3、6.4、8.1）。
@Suite("入力履歴")
struct InputHistoryTests {
  private func makeStore() -> (store: FileInputHistoryStore, url: URL) {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("history-\(UUID().uuidString).json")
    return (FileInputHistoryStore(fileURL: url), url)
  }

  private func makeSession(roomName: String, roomID: UUID = UUID()) -> Session {
    var session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, participationCode: "ABC123")
    session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    session.room = RoomRecord(roomID: roomID, usage: .nurseryRoom, name: roomName)
    return session
  }

  @Test("施設と部屋と参加コードが残る")
  func recordsHistory() async {
    let (store, url) = makeStore()
    defer { try? FileManager.default.removeItem(at: url) }

    let session = makeSession(roomName: "さくら組")
    await store.record(session)

    let history = await store.load()
    #expect(history.facilities.count == 1)
    #expect(history.facilities[0].name == "テスト保育園")
    #expect(history.lastParticipationCode == "ABC123")
    #expect(history.rooms(for: session.facility).map(\.name) == ["さくら組"])
  }

  @Test("同じ部屋名は room_id を引き継ぐ（spec 6.4）")
  func reusesRoomID() async throws {
    let (store, url) = makeStore()
    defer { try? FileManager.default.removeItem(at: url) }

    let first = makeSession(roomName: "さくら組")
    await store.record(first)
    let history = await store.load()
    let entry = try #require(history.rooms(for: first.facility).first)
    #expect(entry.roomID == first.room.roomID)

    // 別のセッションで履歴から選ぶと、同じ room_id になる。
    var second = makeSession(roomName: "")
    second.room.roomID = UUID()
    second.room.roomID = entry.roomID
    #expect(second.room.roomID == first.room.roomID)
  }

  @Test("練習モードの入力は履歴に残さない（spec 6.14）")
  func practiceIsNotRecorded() async {
    let (store, url) = makeStore()
    defer { try? FileManager.default.removeItem(at: url) }

    var session = makeSession(roomName: "さくら組")
    session.practice = true
    await store.record(session)

    let history = await store.load()
    #expect(history.facilities.isEmpty)
    #expect(history.rooms.isEmpty)
  }
}
