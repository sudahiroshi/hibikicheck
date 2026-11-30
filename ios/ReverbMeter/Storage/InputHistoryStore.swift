import Foundation

/// 施設と部屋の入力履歴（spec 6.3、6.4、8.1）。
///
/// 2 回目以降の入力を選択で済ませるために残す。部屋名を履歴から選んだ場合は
/// 同じ `room_id` を使う（spec 6.4）。
struct InputHistory: Equatable, Sendable, Codable {
  /// 過去に入力した施設。
  var facilities: [Facility]
  /// 過去に入力した部屋。
  var rooms: [RoomHistoryEntry]
  /// 前回の参加コード（spec 6.2 で初期表示に使う）。
  var lastParticipationCode: String?

  private enum CodingKeys: String, CodingKey {
    case facilities
    case rooms
    case lastParticipationCode = "last_participation_code"
  }

  /// 各項目を指定して作る。
  init(
    facilities: [Facility] = [], rooms: [RoomHistoryEntry] = [],
    lastParticipationCode: String? = nil
  ) {
    self.facilities = facilities
    self.rooms = rooms
    self.lastParticipationCode = lastParticipationCode
  }

  /// 指定した施設で過去に入力した部屋。
  func rooms(for facility: Facility) -> [RoomHistoryEntry] {
    let key = RoomHistoryEntry.facilityKey(for: facility)
    return rooms.filter { $0.facilityKey == key }
  }
}

/// 部屋の履歴の 1 件。
struct RoomHistoryEntry: Equatable, Sendable, Codable, Identifiable {
  /// 部屋の識別子。選び直したときはこれを引き継ぐ。
  var roomID: UUID
  /// どの施設の部屋か。
  var facilityKey: String
  /// 部屋名。
  var name: String
  /// 用途。
  var usage: RoomUsage

  var id: UUID { roomID }

  private enum CodingKeys: String, CodingKey {
    case roomID = "room_id"
    case facilityKey = "facility_key"
    case name
    case usage
  }

  /// 施設を一意に表すキー。
  static func facilityKey(for facility: Facility) -> String {
    [facility.prefecture, facility.city.trimmed, facility.name.trimmed].joined(separator: "|")
  }
}

/// 入力履歴の保存（spec 16.1）。
protocol InputHistoryStoring: Sendable {
  /// 保存されている履歴。
  func load() async -> InputHistory
  /// セッションの内容を履歴に加える。
  func record(_ session: Session) async
}

/// ファイルとして保存する実装。
struct FileInputHistoryStore: InputHistoryStoring {
  /// 保存先のファイル。
  let fileURL: URL

  /// 既定の場所（Application Support）で作る。
  init(fileURL: URL? = nil) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      self.fileURL = (base.first ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("input-history.json")
    }
  }

  func load() async -> InputHistory {
    guard let data = try? Data(contentsOf: fileURL),
      let history = try? SessionCoding.makeDecoder().decode(InputHistory.self, from: data)
    else { return InputHistory() }
    return history
  }

  func record(_ session: Session) async {
    // 練習モードの入力は履歴に残さない（spec 6.14）。
    guard !session.practice else { return }
    var history = await load()

    if session.facility.isComplete,
      !history.facilities.contains(where: {
        RoomHistoryEntry.facilityKey(for: $0) == RoomHistoryEntry.facilityKey(for: session.facility)
      })
    {
      history.facilities.append(session.facility)
    }

    let roomName = session.room.name.trimmed
    if !roomName.isEmpty {
      let key = RoomHistoryEntry.facilityKey(for: session.facility)
      if let index = history.rooms.firstIndex(where: {
        $0.facilityKey == key && $0.name == roomName
      }) {
        history.rooms[index].roomID = session.room.roomID
        history.rooms[index].usage = session.room.usage
      } else {
        history.rooms.append(
          RoomHistoryEntry(
            roomID: session.room.roomID, facilityKey: key, name: roomName,
            usage: session.room.usage))
      }
    }

    if !session.participationCode.trimmed.isEmpty {
      history.lastParticipationCode = session.participationCode.trimmed
    }

    try? FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? SessionCoding.makeEncoder().encode(history).write(to: fileURL, options: .atomic)
  }
}
