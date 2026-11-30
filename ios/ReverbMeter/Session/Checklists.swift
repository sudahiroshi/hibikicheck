import Foundation

/// 準備チェックの 1 項目。
struct ChecklistItem: Equatable, Sendable, Identifiable {
  /// `session.json` に記録するキー。
  let key: String
  /// 画面に出す文面。
  let text: String
  /// 確認済みか。
  var isChecked: Bool

  var id: String { key }

  /// 各項目を指定して作る。
  init(key: String, text: String, isChecked: Bool = false) {
    self.key = key
    self.text = text
    self.isChecked = isChecked
  }
}

/// 2 つの準備チェック（spec 6.6、6.7、7.3 の `checklists`）。
struct Checklists: Equatable, Sendable {
  /// iPhone の準備（spec 6.6）。
  var phone: [ChecklistItem]
  /// 部屋の準備（spec 6.7）。
  var room: [ChecklistItem]

  /// 既定の項目で作る。
  init(
    phone: [ChecklistItem] = Checklists.defaultPhoneItems,
    room: [ChecklistItem] = Checklists.defaultRoomItems
  ) {
    self.phone = phone
    self.room = room
  }

  /// iPhone の準備チェックの項目（spec 6.6）。
  static let defaultPhoneItems: [ChecklistItem] = [
    ChecklistItem(key: "airplane_mode", text: "機内モードまたは集中モードにした（着信や通知音を防ぐ）"),
    ChecklistItem(key: "bluetooth_disconnected", text: "Bluetooth イヤホンなどの接続を切った"),
    ChecklistItem(key: "volume_max", text: "音量を最大にした"),
    ChecklistItem(key: "case_removed", text: "マイク・スピーカーをふさぐケースを外した"),
    ChecklistItem(key: "battery_sufficient", text: "充電が十分にある"),
  ]

  /// 2台モードのときだけ加える項目（spec 6.6）。
  static let dualModePhoneItem = ChecklistItem(
    key: "second_device_connected", text: "2台目でもアプリを起動し、接続した")

  /// 部屋の準備チェックの項目（spec 6.7）。
  static let defaultRoomItems: [ChecklistItem] = [
    ChecklistItem(key: "tidied", text: "部屋をできるだけ片付けた"),
    ChecklistItem(key: "others_left", text: "測定者以外は部屋の外に出た"),
    ChecklistItem(key: "windows_doors_closed", text: "窓とドアを閉めた"),
    ChecklistItem(key: "curtains_open", text: "カーテンを全開にした（カーテンがない場合はチェックのみ）"),
    ChecklistItem(key: "appliances_off", text: "エアコン・換気扇・空気清浄機などを止めた"),
    ChecklistItem(key: "no_external_noise", text: "屋外や隣の部屋から目立った雑音がない"),
    ChecklistItem(key: "stay_quiet", text: "測定中は動かず、話さず、物音を立てない"),
  ]

  /// すべての項目が確認済みか。
  static func isComplete(_ items: [ChecklistItem]) -> Bool {
    items.allSatisfy(\.isChecked)
  }

  /// 2台モードの項目を含めた iPhone の準備チェック。
  static func phoneItems(forDualMode isDual: Bool) -> [ChecklistItem] {
    isDual ? defaultPhoneItems + [dualModePhoneItem] : defaultPhoneItems
  }
}

extension Checklists: Codable {
  private enum CodingKeys: String, CodingKey {
    case phone = "iphone"
    case room
  }

  /// `session.json` にはキーと確認結果の対応で記録する（spec 7.3）。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let phoneValues = try container.decode([String: Bool].self, forKey: .phone)
    let roomValues = try container.decode([String: Bool].self, forKey: .room)
    func restore(_ template: [ChecklistItem], _ values: [String: Bool]) -> [ChecklistItem] {
      template.map { item in
        var restored = item
        restored.isChecked = values[item.key] ?? false
        return restored
      }
    }
    // 2台モードの項目が記録されていれば加える。
    var phoneTemplate = Checklists.defaultPhoneItems
    if phoneValues[Checklists.dualModePhoneItem.key] != nil {
      phoneTemplate.append(Checklists.dualModePhoneItem)
    }
    self.init(
      phone: restore(phoneTemplate, phoneValues),
      room: restore(Checklists.defaultRoomItems, roomValues))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(
      Dictionary(uniqueKeysWithValues: phone.map { ($0.key, $0.isChecked) }), forKey: .phone)
    try container.encode(
      Dictionary(uniqueKeysWithValues: room.map { ($0.key, $0.isChecked) }), forKey: .room)
  }
}
