import AcousticsCore
import Foundation

/// 測定条件（spec 6.5、7.3 の `conditions`）。
struct MeasurementConditions: Equatable, Sendable, Codable {
  /// 温度 [℃]。不明なら `nil`。
  var temperatureC: Double?
  /// 湿度 [%]。不明なら `nil`。
  var humidityPct: Double?
  /// 選んだ測定モード。
  var mode: MeasurementMode
  /// アプリが推奨したモード（spec 4.3）。選択と推奨の両方を記録する。
  var modeRecommended: MeasurementMode
  /// 設置方法の初期値（spec 4.5）。位置ごとに変更できる。
  var defaultMounting: MountingMethod

  private enum CodingKeys: String, CodingKey {
    case temperatureC = "temperature_c"
    case humidityPct = "humidity_pct"
    case mode
    case modeRecommended = "mode_recommended"
    case defaultMounting = "default_mounting"
  }

  /// 各項目を指定して作る。
  init(
    temperatureC: Double? = nil,
    humidityPct: Double? = nil,
    mode: MeasurementMode = .single,
    modeRecommended: MeasurementMode = .single,
    defaultMounting: MountingMethod = .tripod
  ) {
    self.temperatureC = temperatureC
    self.humidityPct = humidityPct
    self.mode = mode
    self.modeRecommended = modeRecommended
    self.defaultMounting = defaultMounting
  }

  /// 部屋の容積から推奨するモードを決める（spec 4.3）。
  ///
  /// 容積がしきい値以上なら 2台モードを推奨する。選択は利用者に任せる。
  static func recommendedMode(volumeM3: Double, thresholdM3: Double) -> MeasurementMode {
    volumeM3 >= thresholdM3 ? .dual : .single
  }
}

/// 端末の情報（spec 7.3 の `devices`）。
struct DeviceRecords: Equatable, Sendable, Codable {
  /// 録音側。
  var recorder: RecorderDevice?
  /// 再生側（2台モードのみ）。
  var player: PlayerDevice?

  /// 各項目を指定して作る。
  init(recorder: RecorderDevice? = nil, player: PlayerDevice? = nil) {
    self.recorder = recorder
    self.player = player
  }
}

/// 録音側の端末（spec 7.3）。
struct RecorderDevice: Equatable, Sendable, Codable {
  /// 機種。
  var model: String
  /// iOS のバージョン。
  var ios: String
  /// 選ばれた入力のデータソース。
  var inputDataSource: String?
  /// 選ばれた指向特性。
  var polarPattern: String?

  private enum CodingKeys: String, CodingKey {
    case model
    case ios
    case inputDataSource = "input_data_source"
    case polarPattern = "polar_pattern"
  }

}

/// 再生側の端末（spec 4.9、7.3）。
struct PlayerDevice: Equatable, Sendable, Codable {
  /// 機種。
  var model: String
  /// iOS のバージョン。
  var ios: String

}
