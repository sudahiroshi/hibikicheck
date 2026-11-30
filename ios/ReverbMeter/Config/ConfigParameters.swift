import AcousticsCore
import Foundation

/// 設定 JSON の `params`（spec 9.1）。
///
/// 信号処理のパラメータは `AcousticsCore` の `MeasurementParameters`（`ess` / `analysis` / `qc`）、
/// 測定の進め方に関わる値はこの型が直接持つ。いずれも指定した項目だけが上書きされる。
/// 位置の提示に関するパラメータ（spec 4.4）は段階 4 でここに追加する。
struct ConfigParameters: Equatable, Sendable {
  /// 信号処理（spec 4.2、5 章）。
  var measurement: MeasurementParameters
  /// 2台モードを推奨する部屋の容積のしきい値 [m³]（spec 4.3。todo.md 段階 6）。
  var modeDualVolumeM3: Double
  /// 暗騒音の録音長 [s]（spec 4.7）。
  var noiseDurationS: Double
  /// 測定開始前のカウントダウンの長さ [s]（spec 4.6）。
  var countdownSeconds: Int
  /// 音量テスト（spec 4.8）。
  var volumeTest: VolumeTestParameters
  /// 部屋の寸法の入力範囲（spec 6.4）。
  var roomInput: RoomInputLimits
  /// 参加コードの形式（spec 7.1）。
  var participationCode: ParticipationCodeRules
  /// 測定位置の提示（spec 4.4）。
  var positioning: PositioningParameters
  /// 設置方法の案内（spec 4.5）。
  var mounting: MountingParameters
  /// 2台モードの待ち時間（spec 4.9）。
  var peer: PeerTimeouts
  /// 送信完了後に端末から音声を消すまでの日数（spec 8.1。todo.md 段階 8）。
  var audioRetentionDays: Int

  init(
    measurement: MeasurementParameters = .default,
    modeDualVolumeM3: Double = 150,
    noiseDurationS: Double = 30,
    countdownSeconds: Int = 10,
    volumeTest: VolumeTestParameters = VolumeTestParameters(),
    roomInput: RoomInputLimits = RoomInputLimits(),
    participationCode: ParticipationCodeRules = ParticipationCodeRules(),
    positioning: PositioningParameters = PositioningParameters(),
    mounting: MountingParameters = MountingParameters(),
    peer: PeerTimeouts = PeerTimeouts(),
    audioRetentionDays: Int = 7
  ) {
    self.measurement = measurement
    self.modeDualVolumeM3 = modeDualVolumeM3
    self.noiseDurationS = noiseDurationS
    self.countdownSeconds = countdownSeconds
    self.volumeTest = volumeTest
    self.roomInput = roomInput
    self.participationCode = participationCode
    self.positioning = positioning
    self.mounting = mounting
    self.peer = peer
    self.audioRetentionDays = audioRetentionDays
  }
}

extension ConfigParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case modeDualVolumeM3 = "mode_dual_volume_m3"
    case noiseDurationS = "noise_duration_s"
    case countdownSeconds = "countdown_seconds"
    case volumeTest = "volume_test"
    case roomInput = "room_input"
    case participationCode = "participation_code"
    case positioning
    case mounting
    case peer
    case audioRetentionDays = "audio_retention_days"
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = ConfigParameters()
    self.init(
      // 信号処理のパラメータは同じ階層の `ess` / `analysis` / `qc` から読む。
      measurement: try MeasurementParameters(from: decoder),
      modeDualVolumeM3: try container.decodeIfPresent(Double.self, forKey: .modeDualVolumeM3)
        ?? fallback.modeDualVolumeM3,
      noiseDurationS: try container.decodeIfPresent(Double.self, forKey: .noiseDurationS)
        ?? fallback.noiseDurationS,
      countdownSeconds: try container.decodeIfPresent(Int.self, forKey: .countdownSeconds)
        ?? fallback.countdownSeconds,
      volumeTest: try container.decodeIfPresent(VolumeTestParameters.self, forKey: .volumeTest)
        ?? fallback.volumeTest,
      roomInput: try container.decodeIfPresent(RoomInputLimits.self, forKey: .roomInput)
        ?? fallback.roomInput,
      participationCode: try container.decodeIfPresent(
        ParticipationCodeRules.self, forKey: .participationCode) ?? fallback.participationCode,
      positioning: try container.decodeIfPresent(PositioningParameters.self, forKey: .positioning)
        ?? fallback.positioning,
      mounting: try container.decodeIfPresent(MountingParameters.self, forKey: .mounting)
        ?? fallback.mounting,
      peer: try container.decodeIfPresent(PeerTimeouts.self, forKey: .peer) ?? fallback.peer,
      audioRetentionDays: try container.decodeIfPresent(Int.self, forKey: .audioRetentionDays)
        ?? fallback.audioRetentionDays
    )
  }

  func encode(to encoder: any Encoder) throws {
    try measurement.encode(to: encoder)
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(modeDualVolumeM3, forKey: .modeDualVolumeM3)
    try container.encode(noiseDurationS, forKey: .noiseDurationS)
    try container.encode(countdownSeconds, forKey: .countdownSeconds)
    try container.encode(volumeTest, forKey: .volumeTest)
    try container.encode(roomInput, forKey: .roomInput)
    try container.encode(participationCode, forKey: .participationCode)
    try container.encode(positioning, forKey: .positioning)
    try container.encode(mounting, forKey: .mounting)
    try container.encode(peer, forKey: .peer)
    try container.encode(audioRetentionDays, forKey: .audioRetentionDays)
  }
}

/// 音量テストの判定値（spec 4.8）。
struct VolumeTestParameters: Equatable, Sendable {
  /// これ以上のピークを音割れとみなす [dBFS]。
  var clippingPeakDbfs: Double
  /// 音割れしたときにデジタル振幅を下げる量 [dB]。
  var attenuationStepDb: Double
  /// これ未満のピークなら、スピーカーがふさがれていないか案内する [dBFS]。
  var lowPeakDbfs: Double
  /// 音割れが収まらない場合に打ち切るまでの回数。
  ///
  /// spec 4.8 は回数を定めていないため、繰り返しが止まらないよう上限を設ける。
  var maximumAttempts: Int

  init(
    clippingPeakDbfs: Double = -1.0,
    attenuationStepDb: Double = 6.0,
    lowPeakDbfs: Double = -40.0,
    maximumAttempts: Int = 3
  ) {
    self.clippingPeakDbfs = clippingPeakDbfs
    self.attenuationStepDb = attenuationStepDb
    self.lowPeakDbfs = lowPeakDbfs
    self.maximumAttempts = maximumAttempts
  }
}

extension VolumeTestParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case clippingPeakDbfs = "clipping_peak_dbfs"
    case attenuationStepDb = "attenuation_step_db"
    case lowPeakDbfs = "low_peak_dbfs"
    case maximumAttempts = "max_attempts"
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = VolumeTestParameters()
    self.init(
      clippingPeakDbfs: try container.decodeIfPresent(Double.self, forKey: .clippingPeakDbfs)
        ?? fallback.clippingPeakDbfs,
      attenuationStepDb: try container.decodeIfPresent(Double.self, forKey: .attenuationStepDb)
        ?? fallback.attenuationStepDb,
      lowPeakDbfs: try container.decodeIfPresent(Double.self, forKey: .lowPeakDbfs)
        ?? fallback.lowPeakDbfs,
      maximumAttempts: try container.decodeIfPresent(Int.self, forKey: .maximumAttempts)
        ?? fallback.maximumAttempts
    )
  }
}
