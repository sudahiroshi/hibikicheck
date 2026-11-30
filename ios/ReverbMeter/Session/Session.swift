import AcousticsCore
import Foundation

/// 1つの部屋の 1 回分の測定（spec 7.3 の `session.json`）。
///
/// 段階 3 では施設・部屋・測定条件・チェックリストまでを埋める。
/// 位置（段階 4）とテイク（段階 5）は後の段階で埋める。
struct Session: Equatable, Sendable {
  /// データ形式の版。削除や意味の変更をするときに上げる（spec 7.3）。
  static let schemaVersion = "1.0"

  /// データ形式の版。
  var schemaVersion: String
  /// アプリのバージョン。
  var appVersion: String
  /// 設定のバージョン。
  var configVersion: String
  /// 信号処理のバージョン。
  var dspVersion: String
  /// セッションの識別子。
  var sessionID: UUID
  /// 参加コード。
  var participationCode: String
  /// 作成時刻。
  var createdAt: Date
  /// 練習モードか（spec 6.14）。練習のデータは保存も送信もしない。
  var practice: Bool
  /// 施設の情報。
  var facility: Facility
  /// 部屋の情報。
  var room: RoomRecord
  /// 測定条件。
  var conditions: MeasurementConditions
  /// 端末の情報。
  var devices: DeviceRecords
  /// 励振信号のパラメータ。
  var signal: SignalParameters
  /// 準備チェック。
  var checklists: Checklists
  /// 採用した測定位置（段階 4）。
  var positions: [PositionRecord]
  /// 置き換えられた位置（段階 4）。
  var rejectedPositions: [RejectedPositionRecord]
  /// 置き換えを行った回数（段階 4）。
  var replacementRounds: Int
  /// 暗騒音（段階 5）。
  var noise: NoiseRecord?
  /// 音量テスト（段階 5）。
  var volumeTest: [VolumeTestRecord]
  /// テイク（段階 5）。
  var takes: [TakeRecordJSON]
  /// 全体の事後確認（段階 5）。
  var postCheck: PostCheckRecord?
  /// 結果（段階 5）。
  var summary: SummaryRecord?

  /// 新しいセッションを作る。
  init(
    appVersion: String,
    configVersion: String,
    signal: SignalParameters,
    participationCode: String = "",
    practice: Bool = false,
    sessionID: UUID = UUID(),
    createdAt: Date = Date(),
    facility: Facility = Facility(),
    room: RoomRecord = RoomRecord(),
    conditions: MeasurementConditions = MeasurementConditions(),
    devices: DeviceRecords = DeviceRecords(),
    checklists: Checklists = Checklists(),
    positions: [PositionRecord] = [],
    rejectedPositions: [RejectedPositionRecord] = [],
    replacementRounds: Int = 0,
    noise: NoiseRecord? = nil,
    volumeTest: [VolumeTestRecord] = [],
    takes: [TakeRecordJSON] = [],
    postCheck: PostCheckRecord? = nil,
    summary: SummaryRecord? = nil
  ) {
    self.schemaVersion = Session.schemaVersion
    self.appVersion = appVersion
    self.configVersion = configVersion
    self.dspVersion = AcousticsCoreVersion.current
    self.sessionID = sessionID
    self.participationCode = participationCode
    self.createdAt = createdAt
    self.practice = practice
    self.facility = facility
    self.room = room
    self.conditions = conditions
    self.devices = devices
    self.signal = signal
    self.checklists = checklists
    self.positions = positions
    self.rejectedPositions = rejectedPositions
    self.replacementRounds = replacementRounds
    self.noise = noise
    self.volumeTest = volumeTest
    self.takes = takes
    self.postCheck = postCheck
    self.summary = summary
  }
}

extension Session: Codable {
  private enum CodingKeys: String, CodingKey {
    case schemaVersion = "schema_version"
    case appVersion = "app_version"
    case configVersion = "config_version"
    case dspVersion = "dsp_version"
    case sessionID = "session_id"
    case participationCode = "participation_code"
    case createdAt = "created_at"
    case practice
    case facility
    case room
    case conditions
    case devices
    case signal
    case checklists
    case positions
    case rejectedPositions = "rejected_positions"
    case replacementRounds = "replacement_rounds"
    case noise
    case volumeTest = "volume_test"
    case takes
    case postCheck = "post_check"
    case summary
  }
}

/// `session.json` の読み書き（spec 7.3）。
enum SessionCoding {
  /// 時刻はタイムゾーン付きの ISO 8601 で書く（spec 7.3）。
  ///
  /// `ISO8601DateFormatter` は `Sendable` ではないので、使うたびに作る。
  /// 読み書きの回数は多くないため、作り直す費用は問題にならない。
  private static func makeDateFormatter() -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = TimeZone.current
    return formatter
  }

  /// 書き出し用のエンコーダ。
  static func makeEncoder(prettyPrinted: Bool = true) -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
    let formatter = makeDateFormatter()
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(formatter.string(from: date))
    }
    return encoder
  }

  /// 読み込み用のデコーダ。
  static func makeDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    let formatter = makeDateFormatter()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      let text = try container.decode(String.self)
      guard let date = formatter.date(from: text) else {
        throw DecodingError.dataCorrupted(
          DecodingError.Context(
            codingPath: decoder.codingPath, debugDescription: "時刻を読めません: \(text)"))
      }
      return date
    }
    return decoder
  }

  /// `session.json` のデータにする。
  static func encode(_ session: Session) throws -> Data {
    try makeEncoder().encode(session)
  }

  /// `session.json` のデータから読み込む。
  static func decode(_ data: Data) throws -> Session {
    try makeDecoder().decode(Session.self, from: data)
  }
}
