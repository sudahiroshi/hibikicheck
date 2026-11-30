import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// `session.json` の形式（spec 7.3、plan 段階 3 の完了条件）。
@Suite("session.json の形式")
struct SessionCodingTests {
  private func makeSession() -> Session {
    var session = Session(
      appVersion: "0.1.0", configVersion: "2026-11-30.1", signal: .default,
      participationCode: "ABC123")
    session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    session.room = RoomRecord(
      usage: .nurseryRoom, name: "さくら組", shape: .rectangle, widthM: 6.0, depthM: 8.0,
      ceiling: CeilingRecord(type: .flat, heightM: 2.5))
    session.conditions = MeasurementConditions(
      temperatureC: 22.5, humidityPct: 50, mode: .single, modeRecommended: .single,
      defaultMounting: .tripod)
    session.checklists.phone[0].isChecked = true
    return session
  }

  @Test("spec 7.3 のキーで書き出される")
  func encodesSpecifiedKeys() throws {
    let data = try SessionCoding.encode(makeSession())
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

    for key in [
      "schema_version", "app_version", "config_version", "dsp_version", "session_id",
      "participation_code", "created_at", "practice", "facility", "room", "conditions",
      "devices", "signal", "checklists", "positions", "rejected_positions",
      "replacement_rounds", "volume_test", "takes",
    ] {
      #expect(object[key] != nil, "\(key) が無い")
    }
    #expect(object["schema_version"] as? String == "1.0")
    #expect(object["dsp_version"] as? String == AcousticsCoreVersion.current)

    let room = try #require(object["room"] as? [String: Any])
    for key in [
      "room_id", "usage", "name", "shape", "width_m", "depth_m", "ceiling",
      "volume_m3", "surface_m2", "finish",
    ] {
      #expect(room[key] != nil, "room.\(key) が無い")
    }
    // 容積と表面積は寸法から計算して記録する（spec 6.4）。
    #expect((room["volume_m3"] as? Double) == 120)
    #expect((room["surface_m2"] as? Double) == 166)
    #expect(room["usage"] as? String == "保育室")

    let conditions = try #require(object["conditions"] as? [String: Any])
    #expect(conditions["mode"] as? String == "single")
    #expect(conditions["default_mounting"] as? String == "tripod")
    #expect(conditions["temperature_c"] as? Double == 22.5)

    let signal = try #require(object["signal"] as? [String: Any])
    #expect(signal["f1_hz"] as? Double == 150)
    #expect(signal["sample_rate"] as? Double == 48000)

    let checklists = try #require(object["checklists"] as? [String: Any])
    let phone = try #require(checklists["iphone"] as? [String: Bool])
    #expect(phone["airplane_mode"] == true)
    #expect(phone["volume_max"] == false)
  }

  @Test("時刻はタイムゾーン付きの ISO 8601 で書く（spec 7.3）")
  func encodesDateWithTimeZone() throws {
    let data = try SessionCoding.encode(makeSession())
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let createdAt = try #require(object["created_at"] as? String)
    #expect(createdAt.contains("T"))
    #expect(
      createdAt.hasSuffix("Z") || createdAt.contains("+") || createdAt.dropFirst(11).contains("-"),
      "タイムゾーンが含まれていない: \(createdAt)")
  }

  @Test("書き出して読み戻すと元に戻る")
  func roundTrip() throws {
    let session = makeSession()
    let restored = try SessionCoding.decode(try SessionCoding.encode(session))
    #expect(restored.sessionID == session.sessionID)
    #expect(restored.facility == session.facility)
    #expect(restored.room == session.room)
    #expect(restored.conditions == session.conditions)
    #expect(restored.checklists == session.checklists)
    #expect(abs(restored.createdAt.timeIntervalSince(session.createdAt)) < 1)
  }

  @Test("凹凸の部屋も往復できる")
  func roundTripNotchedRoom() throws {
    var session = makeSession()
    session.room.shape = .notched
    session.room.notch = NotchRecord(corner: .rightFront, widthM: 2.0, depthM: 1.5)
    session.room.ceiling = CeilingRecord(
      type: .sloped, heightM: 3.0, maximumM: 3.5, minimumM: 2.5)
    session.room.finish.remainingObjects = [.piano, .shelf]

    let restored = try SessionCoding.decode(try SessionCoding.encode(session))
    #expect(restored.room.notch == session.room.notch)
    #expect(restored.room.ceiling == session.room.ceiling)
    #expect(restored.room.finish.remainingObjects == [.piano, .shelf])
    #expect(restored.room.volumeM3 == session.room.volumeM3)
  }
}
