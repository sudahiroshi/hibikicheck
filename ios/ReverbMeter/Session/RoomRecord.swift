import Foundation

/// 部屋の情報（spec 6.4、7.3 の `room`）。
struct RoomRecord: Equatable, Sendable {
  /// 部屋の識別子。同じ部屋を測り直す場合は同じ値を使う（spec 6.4）。
  var roomID: UUID
  /// 用途。
  var usage: RoomUsage
  /// 用途が「その他」の場合の自由記述。
  var usageOther: String?
  /// 部屋名。
  var name: String
  /// 部屋の形。
  var shape: RoomShape
  /// 幅 W [m]（外周長方形）。
  var widthM: Double
  /// 奥行き D [m]（外周長方形）。
  var depthM: Double
  /// 切り欠き（凹凸の場合）。
  var notch: NotchRecord?
  /// 天井。
  var ceiling: CeilingRecord
  /// 内装など。
  var finish: FinishRecord

  /// 各項目を指定して作る。
  init(
    roomID: UUID = UUID(),
    usage: RoomUsage = .nurseryRoom,
    usageOther: String? = nil,
    name: String = "",
    shape: RoomShape = .rectangle,
    widthM: Double = 6.0,
    depthM: Double = 8.0,
    notch: NotchRecord? = nil,
    ceiling: CeilingRecord = CeilingRecord(),
    finish: FinishRecord = FinishRecord()
  ) {
    self.roomID = roomID
    self.usage = usage
    self.usageOther = usageOther
    self.name = name
    self.shape = shape
    self.widthM = widthM
    self.depthM = depthM
    self.notch = notch
    self.ceiling = ceiling
    self.finish = finish
  }

  /// 容積と表面積の計算に使う形（spec 6.4）。
  var geometry: RoomGeometry {
    RoomGeometry(
      widthM: widthM, depthM: depthM,
      notch: shape == .notched
        ? notch.map { RoomGeometry.Notch(widthM: $0.widthM, depthM: $0.depthM) } : nil,
      ceilingHeightM: ceiling.effectiveHeightM)
  }

  /// 容積 V [m³]。
  var volumeM3: Double { geometry.volumeM3 }
  /// 表面積 S [m²]。
  var surfaceAreaM2: Double { geometry.surfaceAreaM2 }
}

/// 切り欠き（spec 6.4）。
struct NotchRecord: Equatable, Sendable, Codable {
  /// 位置。
  var corner: NotchCorner
  /// 幅 [m]。
  var widthM: Double
  /// 奥行き [m]。
  var depthM: Double

  private enum CodingKeys: String, CodingKey {
    case corner
    case widthM = "width_m"
    case depthM = "depth_m"
  }

  /// 各項目を指定して作る。
  init(corner: NotchCorner = .leftBack, widthM: Double = 2.0, depthM: Double = 2.0) {
    self.corner = corner
    self.widthM = widthM
    self.depthM = depthM
  }
}

/// 天井（spec 6.4）。
struct CeilingRecord: Equatable, Sendable, Codable {
  /// 形。
  var type: CeilingType
  /// 平らな場合の高さ [m]。傾斜の場合は平均高さを入れる。
  var heightM: Double
  /// 傾斜の場合の最も高い所 [m]。
  var maximumM: Double?
  /// 傾斜の場合の最も低い所 [m]。
  var minimumM: Double?

  private enum CodingKeys: String, CodingKey {
    case type
    case heightM = "height_m"
    case maximumM = "max_m"
    case minimumM = "min_m"
  }

  /// 各項目を指定して作る。
  init(
    type: CeilingType = .flat, heightM: Double = 2.7, maximumM: Double? = nil,
    minimumM: Double? = nil
  ) {
    self.type = type
    self.heightM = heightM
    self.maximumM = maximumM
    self.minimumM = minimumM
  }

  /// 計算に使う高さ [m]。傾斜の場合は平均高さ（spec 6.4）。
  var effectiveHeightM: Double {
    guard type == .sloped, let maximumM, let minimumM else { return heightM }
    return RoomGeometry.averageCeilingHeightM(maximumM: maximumM, minimumM: minimumM)
  }
}

/// 内装など（spec 6.4、7.3 の `room.finish`）。
struct FinishRecord: Equatable, Sendable, Codable {
  /// 床。
  var floor: FloorFinish
  /// 天井の仕上げ。
  var ceiling: CeilingFinish
  /// 窓の面積。
  var windowArea: WindowArea
  /// カーテンがあるか。
  var curtain: Bool
  /// 可動式の間仕切り。
  var partition: Partition
  /// 扉のない開口部で隣とつながっているか。
  var opening: Bool
  /// 残っている大きな物。
  var remainingObjects: [RemainingObject]

  private enum CodingKeys: String, CodingKey {
    case floor
    case ceiling
    case windowArea = "window_area"
    case curtain
    case partition
    case opening
    case remainingObjects = "remaining_objects"
  }

  /// 各項目を指定して作る。
  init(
    floor: FloorFinish = .flooring,
    ceiling: CeilingFinish = .unknown,
    windowArea: WindowArea = .medium,
    curtain: Bool = true,
    partition: Partition = .none,
    opening: Bool = false,
    remainingObjects: [RemainingObject] = [.none]
  ) {
    self.floor = floor
    self.ceiling = ceiling
    self.windowArea = windowArea
    self.curtain = curtain
    self.partition = partition
    self.opening = opening
    self.remainingObjects = remainingObjects
  }
}

extension RoomRecord: Codable {
  private enum CodingKeys: String, CodingKey {
    case roomID = "room_id"
    case usage
    case usageOther = "usage_other"
    case name
    case shape
    case widthM = "width_m"
    case depthM = "depth_m"
    case notch
    case ceiling
    case volumeM3 = "volume_m3"
    case surfaceAreaM2 = "surface_m2"
    case finish
  }

  /// `volume_m3` と `surface_m2` は寸法から計算した値なので、読み込み時は計算し直す。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      roomID: try container.decode(UUID.self, forKey: .roomID),
      usage: try container.decode(RoomUsage.self, forKey: .usage),
      usageOther: try container.decodeIfPresent(String.self, forKey: .usageOther),
      name: try container.decode(String.self, forKey: .name),
      shape: try container.decode(RoomShape.self, forKey: .shape),
      widthM: try container.decode(Double.self, forKey: .widthM),
      depthM: try container.decode(Double.self, forKey: .depthM),
      notch: try container.decodeIfPresent(NotchRecord.self, forKey: .notch),
      ceiling: try container.decode(CeilingRecord.self, forKey: .ceiling),
      finish: try container.decode(FinishRecord.self, forKey: .finish))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(roomID, forKey: .roomID)
    try container.encode(usage, forKey: .usage)
    try container.encode(usageOther, forKey: .usageOther)
    try container.encode(name, forKey: .name)
    try container.encode(shape, forKey: .shape)
    try container.encode(widthM, forKey: .widthM)
    try container.encode(depthM, forKey: .depthM)
    try container.encodeIfPresent(shape == .notched ? notch : nil, forKey: .notch)
    try container.encode(ceiling, forKey: .ceiling)
    try container.encode(volumeM3, forKey: .volumeM3)
    try container.encode(surfaceAreaM2, forKey: .surfaceAreaM2)
    try container.encode(finish, forKey: .finish)
  }
}
