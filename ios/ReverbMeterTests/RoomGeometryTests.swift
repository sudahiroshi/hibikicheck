import Foundation
import Testing

@testable import ReverbMeter

/// 容積 V と表面積 S の計算（spec 6.4）。
@Suite("部屋の形と大きさ")
struct RoomGeometryTests {
  @Test("長方形の部屋")
  func rectangle() {
    let geometry = RoomGeometry(widthM: 6, depthM: 8, ceilingHeightM: 2.5)
    #expect(geometry.floorAreaM2 == 48)
    #expect(geometry.volumeM3 == 120)
    // 床 48 ＋ 天井 48 ＋ 壁 2*(6+8)*2.5 = 70
    #expect(geometry.surfaceAreaM2 == 166)
  }

  @Test("傾斜天井は平均高さで計算する（spec 6.4）")
  func slopedCeiling() {
    let height = RoomGeometry.averageCeilingHeightM(maximumM: 3.5, minimumM: 2.5)
    #expect(height == 3.0)
    let geometry = RoomGeometry(widthM: 4, depthM: 5, ceilingHeightM: height)
    #expect(geometry.volumeM3 == 60)
  }

  @Test("凹凸の部屋は外周長方形から切り欠きを引く。外周長は外周長方形と同じ（spec 6.4）")
  func notchedRoom() {
    let geometry = RoomGeometry(
      widthM: 6, depthM: 8, notch: RoomGeometry.Notch(widthM: 2, depthM: 3), ceilingHeightM: 2.5)
    #expect(geometry.floorAreaM2 == 42)
    #expect(geometry.volumeM3 == 105)
    // 外周長は長方形のまま 2*(6+8) = 28
    #expect(geometry.perimeterM == 28)
    #expect(geometry.surfaceAreaM2 == 42 * 2 + 28 * 2.5)
  }

  @Test("部屋の記録から計算できる")
  func fromRoomRecord() {
    var room = RoomRecord(widthM: 6, depthM: 8)
    room.ceiling = CeilingRecord(type: .flat, heightM: 2.5)
    #expect(room.volumeM3 == 120)

    room.ceiling = CeilingRecord(type: .sloped, heightM: 2.5, maximumM: 3.5, minimumM: 2.5)
    #expect(room.volumeM3 == 144)

    room.shape = .notched
    room.notch = NotchRecord(corner: .leftBack, widthM: 2, depthM: 3)
    #expect(room.volumeM3 == 42 * 3.0)
  }

  @Test("切り欠きの指定は長方形の部屋では使わない")
  func notchIgnoredForRectangle() {
    var room = RoomRecord(widthM: 6, depthM: 8)
    room.shape = .rectangle
    room.notch = NotchRecord(corner: .leftBack, widthM: 2, depthM: 3)
    room.ceiling = CeilingRecord(type: .flat, heightM: 2.5)
    #expect(room.volumeM3 == 120)
  }
}

/// 入力の規則（spec 6.4、7.1）。
@Suite("入力の規則")
struct InputRulesTests {
  @Test("部屋の寸法の範囲（spec 6.4）")
  func roomLimits() {
    let limits = RoomInputLimits()
    #expect(limits.isValidDimension(1.5))
    #expect(limits.isValidDimension(30.0))
    #expect(!limits.isValidDimension(1.4))
    #expect(!limits.isValidDimension(30.1))
    #expect(limits.isValidCeilingHeight(2.0))
    #expect(limits.isValidCeilingHeight(10.0))
    #expect(!limits.isValidCeilingHeight(1.9))
  }

  @Test("参加コードは英数字 6〜12 文字（spec 7.1）")
  func participationCode() {
    let rules = ParticipationCodeRules()
    #expect(rules.isValidFormat("ABC123"))
    #expect(rules.isValidFormat("abcdef123456"))
    #expect(!rules.isValidFormat("ABC12"))
    #expect(!rules.isValidFormat("abcdef1234567"))
    #expect(!rules.isValidFormat("ABC-123"))
    #expect(!rules.isValidFormat("コード123"))
    #expect(rules.isValidFormat("  ABC123  "), "前後の空白は無視する")
  }

  @Test("設定 JSON で範囲を変えられる")
  func overrideFromConfig() throws {
    let json = """
      {"config_version":"t","params":{"room_input":{"dimension_range_m":[2.0,20.0]},
      "participation_code":{"min_length":4}}}
      """
    let config = try ConfigLoader.decode(Data(json.utf8))
    #expect(config.params.roomInput.dimensionRangeM == 2.0...20.0)
    #expect(config.params.roomInput.ceilingHeightRangeM == 2.0...10.0, "指定していない項目は既定値")
    #expect(config.params.participationCode.minimumLength == 4)
    #expect(config.params.participationCode.maximumLength == 12)
  }

  @Test("設定 JSON で文面を差し替えられる（spec 6.1）")
  func overrideTexts() throws {
    let json = """
      {"config_version":"t","texts":{"overview_notice":"別の注意書き"}}
      """
    let config = try ConfigLoader.decode(Data(json.utf8))
    #expect(config.texts.overviewNotice == "別の注意書き")
    #expect(config.texts.consentFacility == TextCatalog.default.consentFacility)
  }
}
