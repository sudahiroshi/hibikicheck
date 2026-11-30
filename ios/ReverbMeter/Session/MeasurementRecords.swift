import AcousticsCore
import Foundation

/// 測定位置（spec 4.4、7.3 の `positions`）。段階 4 で埋める。
struct PositionRecord: Equatable, Sendable, Codable {
  /// 位置の記号（M1、S1、P1 など）。
  var label: String
  /// 役割（録音側 / 再生側）。
  var role: String
  /// 幅方向の比率。
  var fx: Double
  /// 奥行き方向の比率。
  var fy: Double
  /// 実寸 [m]。
  var xM: Double
  /// 実寸 [m]。
  var yM: Double
  /// 位置の決まり方（initial / replaced / manual / adjusted）。
  var source: String
  /// 緩めた制約（spec 4.4.4）。
  var relaxedConstraints: [String]
  /// 満たさない制約（spec 4.4.5）。
  var violations: [String]

  private enum CodingKeys: String, CodingKey {
    case label, role, fx, fy
    case xM = "x_m"
    case yM = "y_m"
    case source
    case relaxedConstraints = "relaxed_constraints"
    case violations
  }
}

/// 置き換えられた位置（spec 7.3 の `rejected_positions`）。
struct RejectedPositionRecord: Equatable, Sendable, Codable {
  /// 位置の記号。
  var label: String
  /// 幅方向の比率。
  var fx: Double
  /// 奥行き方向の比率。
  var fy: Double
  /// 何回目の置き換えか。
  var round: Int
}

/// 暗騒音（spec 4.7、7.3 の `noise`）。
struct NoiseRecord: Equatable, Sendable, Codable {
  /// ファイル名。
  var file: String
  /// 全体のレベル [dBFS]。
  var levelDbfs: Double
  /// 帯域ごとのレベル [dBFS]。キーは中心周波数。
  var bandLevelsDbfs: [String: Double]

  private enum CodingKeys: String, CodingKey {
    case file
    case levelDbfs = "level_dbfs"
    case bandLevelsDbfs = "band_levels_dbfs"
  }
}

/// 音量テスト（spec 4.8、7.3 の `volume_test`）。
struct VolumeTestRecord: Equatable, Sendable, Codable {
  /// ファイル名。
  var file: String
  /// 録音のピーク [dBFS]。
  var peakDbfs: Double
  /// 使ったデジタル振幅 [dBFS]。
  var amplitudeDbfs: Double

  private enum CodingKeys: String, CodingKey {
    case file
    case peakDbfs = "peak_dbfs"
    case amplitudeDbfs = "amplitude_dbfs"
  }
}

/// 設置方法の記録（spec 4.5、7.3 の `takes[].mounting`）。
struct MountingRecord: Equatable, Sendable, Codable {
  /// 方法。
  var method: MountingMethod
  /// 三脚の高さ [m]。
  var heightM: Double?
  /// 置いた物（椅子や机の上の場合）。
  var object: String?
  /// 室内の人数（手持ちの場合）。
  var peopleInRoom: Int?

  private enum CodingKeys: String, CodingKey {
    case method
    case heightM = "height_m"
    case object
    case peopleInRoom = "people_in_room"
  }
}

/// 1 テイクの記録（spec 4.6、7.3 の `takes`）。段階 5 で埋める。
struct TakeRecordJSON: Equatable, Sendable, Codable {
  /// テイクの識別子。
  var takeID: UUID
  /// 位置（組 `M1S1` または測定点 `P1`）。
  var position: String
  /// テイク番号（1 始まり）。
  var takeNumber: Int
  /// 採用するテイクか（最後に測定したもの）。
  var adopted: Bool
  /// 生の録音のファイル名。
  var recordingFile: String
  /// インパルス応答のファイル名。
  var impulseResponseFile: String
  /// 設置方法（録音側・再生側）。
  var mounting: [String: MountingRecord]
  /// システム音量（録音側・再生側）。
  var systemVolume: [String: Float]
  /// 測定を始めた時刻。
  var startedAt: Date
  /// 直接音を除去した時間窓 [ms]。
  var directRemovalMs: Double?
  /// 品質チェック。
  var qualityCheck: QualityCheckRecord
  /// 利用者が雑音ありと答えたか（spec 4.6）。
  var userReportedNoise: Bool
  /// 指標ごと・帯域ごとの結果 [s]。
  var results: [String: [String: Double]]

  private enum CodingKeys: String, CodingKey {
    case takeID = "take_id"
    case position = "pos"
    case takeNumber = "take_no"
    case adopted
    case recordingFile = "rec_file"
    case impulseResponseFile = "ir_file"
    case mounting
    case systemVolume = "system_volume"
    case startedAt = "started_at"
    case directRemovalMs = "direct_removal_ms"
    case qualityCheck = "qc"
    case userReportedNoise = "user_reported_noise"
    case results
  }
}

/// 品質チェックの記録（spec 5.5、7.3 の `takes[].qc`）。
struct QualityCheckRecord: Equatable, Sendable, Codable {
  /// 判定。
  var result: String
  /// 音割れの有無。
  var clipping: Bool
  /// 帯域ごとの使える減衰の幅 [dB]。
  var decayRangeDb: [String: Double]
  /// 帯域ごとの T20 の変動係数 [%]。
  var coefficientOfVariationT20: [String: Double]
  /// 突発雑音の有無。
  var impulsiveNoise: Bool

  private enum CodingKeys: String, CodingKey {
    case result
    case clipping
    case decayRangeDb = "decay_range_db"
    case coefficientOfVariationT20 = "cv_t20"
    case impulsiveNoise = "impulsive_noise"
  }
}

/// 全体の事後確認（spec 6.11、7.3 の `post_check`）。
struct PostCheckRecord: Equatable, Sendable, Codable {
  /// 測定中に部屋の状態を変えなかったか。
  var conditionsUnchanged: Bool
  /// 気づいたこと（自由記述）。
  var note: String

  private enum CodingKeys: String, CodingKey {
    case conditionsUnchanged = "conditions_unchanged"
    case note
  }

  /// 各項目を指定して作る。
  init(conditionsUnchanged: Bool = true, note: String = "") {
    self.conditionsUnchanged = conditionsUnchanged
    self.note = note
  }
}

/// セッションの結果（spec 5.6、7.3 の `summary`）。
struct SummaryRecord: Equatable, Sendable, Codable {
  /// 帯域ごとの T20 の平均 [s]。
  var t20Mean: [String: Double]
  /// 中音域平均 [s]。
  var t20Mid: Double?

  private enum CodingKeys: String, CodingKey {
    case t20Mean = "T20_mean"
    case t20Mid = "T20_mid"
  }

  /// 各項目を指定して作る。
  init(t20Mean: [String: Double] = [:], t20Mid: Double? = nil) {
    self.t20Mean = t20Mean
    self.t20Mid = t20Mid
  }
}
