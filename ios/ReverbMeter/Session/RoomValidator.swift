import Foundation

/// 部屋の入力の検証（spec 6.4）。
///
/// 画面にも測定の進行にも依存しないので、独立した型にして単体で試せるようにする
/// （spec 16.1）。
enum RoomValidator {
  /// 直すべき点を並べる。空なら入力は揃っている。
  ///
  /// - Parameters:
  ///   - room: 入力中の部屋
  ///   - limits: 入力できる範囲（設定 JSON から来る、spec 9.1）
  /// - Returns: 画面に出す文面
  static func messages(for room: RoomRecord, limits: RoomInputLimits) -> [String] {
    var messages: [String] = []
    messages.append(contentsOf: nameMessages(for: room))
    messages.append(contentsOf: dimensionMessages(for: room, limits: limits))
    messages.append(contentsOf: ceilingMessages(for: room, limits: limits))
    messages.append(contentsOf: notchMessages(for: room))
    return messages
  }

  /// 名前と用途。
  private static func nameMessages(for room: RoomRecord) -> [String] {
    var messages: [String] = []
    if room.name.trimmed.isEmpty {
      messages.append("部屋名を入力してください。")
    }
    if room.usage.needsFreeText, (room.usageOther ?? "").trimmed.isEmpty {
      messages.append("用途の内容を入力してください。")
    }
    return messages
  }

  /// 幅と奥行き。
  private static func dimensionMessages(for room: RoomRecord, limits: RoomInputLimits) -> [String] {
    guard !limits.isValidDimension(room.widthM) || !limits.isValidDimension(room.depthM) else {
      return []
    }
    return [
      "幅と奥行きは \(format(limits.dimensionRangeM.lowerBound))〜"
        + "\(format(limits.dimensionRangeM.upperBound)) m の範囲で入力してください。"
    ]
  }

  /// 天井（平らな天井と傾斜天井で確かめる項目が変わる）。
  private static func ceilingMessages(for room: RoomRecord, limits: RoomInputLimits) -> [String] {
    switch room.ceiling.type {
    case .flat:
      guard !limits.isValidCeilingHeight(room.ceiling.heightM) else { return [] }
      return [ceilingRangeMessage(limits)]
    case .sloped:
      guard let maximum = room.ceiling.maximumM, let minimum = room.ceiling.minimumM else {
        return ["天井の最も高い所と最も低い所を入力してください。"]
      }
      if !limits.isValidCeilingHeight(maximum) || !limits.isValidCeilingHeight(minimum) {
        return [ceilingRangeMessage(limits)]
      }
      if maximum < minimum {
        return ["天井の最も高い所は、最も低い所より高くしてください。"]
      }
      return []
    }
  }

  /// 凹凸の切り欠き（spec 6.4）。
  private static func notchMessages(for room: RoomRecord) -> [String] {
    guard room.shape == .notched else { return [] }
    guard let notch = room.notch else {
      return ["切り欠きの大きさを入力してください。"]
    }
    if notch.widthM <= 0 || notch.depthM <= 0 {
      return ["切り欠きの幅と奥行きは 0 より大きくしてください。"]
    }
    if notch.widthM >= room.widthM || notch.depthM >= room.depthM {
      return ["切り欠きは部屋の幅・奥行きより小さくしてください。"]
    }
    return []
  }

  private static func ceilingRangeMessage(_ limits: RoomInputLimits) -> String {
    "天井の高さは \(format(limits.ceilingHeightRangeM.lowerBound))〜"
      + "\(format(limits.ceilingHeightRangeM.upperBound)) m の範囲で入力してください。"
  }

  private static func format(_ value: Double) -> String {
    String(format: "%.1f", value)
  }
}
