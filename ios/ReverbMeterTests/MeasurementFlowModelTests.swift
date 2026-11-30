import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 画面の遷移と入力の検証（spec 6.0〜6.7）。
@MainActor
@Suite("測定の進行")
struct MeasurementFlowModelTests {
  private func makeModel(
    practice: Bool = false, step: FlowStep = .overview
  ) -> (model: MeasurementFlowModel, store: FileSessionStore, directory: URL) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString)", isDirectory: true)
    let store = FileSessionStore(rootDirectory: directory)
    let historyStore = FileInputHistoryStore(
      fileURL: directory.appendingPathComponent("history.json"))
    let session = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, practice: practice)
    let model = MeasurementFlowModel(
      session: session,
      texts: .default,
      parameters: ConfigParameters(),
      store: store,
      historyStore: historyStore,
      deviceInfoProvider: MockDeviceInfoProvider(),
      step: step)
    return (model, store, directory)
  }

  /// 6.1〜6.7 を正しく入力した状態にする。
  private func fillAll(_ model: MeasurementFlowModel) {
    model.facilityApproved = true
    model.dataHandlingUnderstood = true
    model.session.participationCode = "ABC123"
    model.session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    model.session.room.name = "さくら組"
    for index in model.session.checklists.phone.indices {
      model.session.checklists.phone[index].isChecked = true
    }
    for index in model.session.checklists.room.indices {
      model.session.checklists.room[index].isChecked = true
    }
  }

  @Test("進行状況は 13 画面で表す（spec 6.0）")
  func progressText() {
    #expect(FlowStep.total == 13)
    #expect(FlowStep.overview.progressText == "1 / 13")
    #expect(FlowStep.upload.progressText == "13 / 13")
    #expect(FlowStep.roomChecklist.isImplemented)
    #expect(!FlowStep.positions.isImplemented)
  }

  @Test("入力が揃うまで次へ進めない")
  func validationBlocksProgress() async {
    let (model, _, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    // 概要は無条件に進める。
    #expect(model.canProceed)
    await model.proceed()
    #expect(model.step == .consent)

    // 同意と参加コードが揃うまで進めない。
    #expect(!model.canProceed)
    model.facilityApproved = true
    model.dataHandlingUnderstood = true
    #expect(!model.canProceed)
    model.session.participationCode = "ABC"
    #expect(!model.canProceed, "形式が合わないコードでは進めない")
    model.session.participationCode = "ABC123"
    #expect(model.canProceed)

    await model.proceed()
    #expect(model.step == .facility)
    #expect(!model.canProceed)
    model.session.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    #expect(model.canProceed)
  }

  @Test("部屋の入力の誤りを知らせる（spec 6.4）")
  func roomValidation() {
    let (model, _, directory) = makeModel(step: .room)
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(!model.isRoomValid)
    #expect(model.roomValidationMessages.contains { $0.contains("部屋名") })

    model.session.room.name = "さくら組"
    #expect(model.isRoomValid)

    model.session.room.widthM = 0.5
    #expect(!model.isRoomValid)
    model.session.room.widthM = 6.0

    model.session.room.ceiling = CeilingRecord(
      type: .sloped, heightM: 3, maximumM: 2.0, minimumM: 3.0)
    #expect(!model.isRoomValid, "最も高い所が最も低い所より低い")
    model.session.room.ceiling = CeilingRecord(
      type: .sloped, heightM: 3, maximumM: 3.5, minimumM: 2.5)
    #expect(model.isRoomValid)

    model.session.room.shape = .notched
    model.session.room.notch = NotchRecord(corner: .leftBack, widthM: 10, depthM: 1)
    #expect(!model.isRoomValid, "切り欠きが部屋より大きい")
    model.session.room.notch = NotchRecord(corner: .leftBack, widthM: 2, depthM: 1)
    #expect(model.isRoomValid)

    model.session.room.usage = .other
    #expect(!model.isRoomValid, "その他は内容が必要")
    model.session.room.usageOther = "遊戯室"
    #expect(model.isRoomValid)
  }

  @Test("部屋の容積から推奨モードを決める（spec 4.3、6.5）")
  func recommendsModeFromVolume() async {
    let (model, _, directory) = makeModel(step: .room)
    defer { try? FileManager.default.removeItem(at: directory) }

    model.session.room.name = "広い部屋"
    model.session.room.widthM = 10
    model.session.room.depthM = 10
    model.session.room.ceiling = CeilingRecord(type: .flat, heightM: 3.0)
    #expect(model.session.room.volumeM3 == 300)

    await model.proceed()
    #expect(model.step == .conditions)
    #expect(model.session.conditions.modeRecommended == .dual)
    #expect(model.session.conditions.mode == .dual)

    // 選択は利用者に任せる。推奨は記録として残る。
    model.session.conditions.mode = .single
    #expect(model.session.conditions.modeRecommended == .dual)
  }

  @Test("2台モードでは iPhone の準備チェックが増える（spec 6.6）")
  func dualModeAddsChecklistItem() async {
    let (model, _, directory) = makeModel(step: .conditions)
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(model.session.checklists.phone.count == 5)
    model.session.conditions.mode = .dual
    await model.proceed()
    #expect(model.step == .phoneChecklist)
    #expect(model.session.checklists.phone.count == 6)
    #expect(model.session.checklists.phone.last?.key == "second_device_connected")
  }

  @Test("戻れる（spec 6.0）")
  func canGoBack() async {
    let (model, _, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(!model.canGoBack)
    await model.proceed()
    #expect(model.canGoBack)
    model.goBack()
    #expect(model.step == .overview)
  }

  @Test("画面を進むごとに保存され、途中から再開できる（spec 8.2）")
  func savesOnEachStep() async throws {
    let (model, store, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    fillAll(model)
    await model.proceed()
    await model.proceed()
    #expect(model.step == .facility)

    let unfinished = try #require(try await store.unfinished())
    #expect(unfinished.progress.step == .facility)
    #expect(unfinished.session.participationCode == "ABC123")
  }

  @Test("練習モードでは保存しない（spec 6.14）")
  func practiceDoesNotSave() async throws {
    let (model, store, directory) = makeModel(practice: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(model.isPractice)
    fillAll(model)
    await model.proceed()
    let unfinished = try await store.unfinished()
    #expect(unfinished == nil)
  }

  @Test("前回の参加コードを初期表示する（spec 6.2）")
  func restoresLastParticipationCode() async {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let historyStore = FileInputHistoryStore(
      fileURL: directory.appendingPathComponent("history.json"))
    var previous = Session(
      appVersion: "0.1.0", configVersion: "t", signal: .default, participationCode: "XYZ789")
    previous.facility = Facility(prefecture: "千葉県", city: "習志野市", name: "テスト保育園")
    await historyStore.record(previous)

    let model = MeasurementFlowModel(
      session: Session(appVersion: "0.1.0", configVersion: "t", signal: .default),
      texts: .default, parameters: ConfigParameters(),
      store: FileSessionStore(rootDirectory: directory), historyStore: historyStore,
      deviceInfoProvider: MockDeviceInfoProvider())
    await model.load()

    #expect(model.session.participationCode == "XYZ789")
    #expect(model.history.facilities.count == 1)
  }

  @Test("電池が少ないと警告の対象になる（spec 6.6）")
  func lowBatteryIsDetected() async {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    var provider = MockDeviceInfoProvider()
    provider.information = DeviceInformation(
      model: "iPhone00,0", systemVersion: "17.0", batteryLevel: 0.15)
    let model = MeasurementFlowModel(
      session: Session(appVersion: "0.1.0", configVersion: "t", signal: .default),
      texts: .default, parameters: ConfigParameters(),
      store: FileSessionStore(rootDirectory: directory),
      historyStore: FileInputHistoryStore(
        fileURL: directory.appendingPathComponent("history.json")),
      deviceInfoProvider: provider)
    await model.load()

    #expect(model.isBatteryLow)
  }

  @Test("6.1〜6.7 を通して入力できる（plan 段階 3 の完了条件）")
  func walksThroughInputScreens() async throws {
    let (model, store, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    fillAll(model)
    model.session.room.widthM = 6.0
    model.session.room.depthM = 8.0
    model.session.room.ceiling = CeilingRecord(type: .flat, heightM: 2.5)

    var visited: [FlowStep] = [model.step]
    // 進めない状態になっても止まるよう、回数に上限を設ける。
    for _ in 0..<FlowStep.total where model.step != .positions {
      #expect(model.canProceed, "\(model.step) で進めない")
      await model.proceed()
      visited.append(model.step)
    }
    #expect(
      visited == [
        .overview, .consent, .facility, .room, .conditions, .phoneChecklist, .roomChecklist,
        .positions,
      ])

    // 入力した内容が session.json の形式で保存されている。
    let unfinished = try #require(try await store.unfinished())
    let data = try SessionCoding.encode(unfinished.session)
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let room = try #require(object["room"] as? [String: Any])
    #expect(room["name"] as? String == "さくら組")
    #expect(room["volume_m3"] as? Double == 120)
  }
}

/// 画面を行き来しても入力が消えないこと。
@MainActor
@Suite("行き来しても入力が残る")
struct FlowRoundTripTests {
  private func makeModel() -> (model: MeasurementFlowModel, directory: URL) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString)", isDirectory: true)
    let model = MeasurementFlowModel(
      session: Session(appVersion: "0.1.0", configVersion: "t", signal: .default),
      texts: .default, parameters: ConfigParameters(),
      store: FileSessionStore(rootDirectory: directory),
      historyStore: FileInputHistoryStore(
        fileURL: directory.appendingPathComponent("history.json")),
      deviceInfoProvider: MockDeviceInfoProvider(), step: .room)
    model.session.room.name = "さくら組"
    return (model, directory)
  }

  @Test("測定モードを選び直した後に部屋の画面へ戻っても選択が残る")
  func keepsSelectedMode() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    // 広い部屋なので 2台を推奨する。
    model.session.room.widthM = 10
    model.session.room.depthM = 10
    model.session.room.ceiling = CeilingRecord(type: .flat, heightM: 3.0)
    await model.proceed()
    #expect(model.session.conditions.mode == .dual)

    // 利用者が 1台を選び、部屋の画面へ戻ってまた進む。
    model.session.conditions.mode = .single
    model.goBack()
    await model.proceed()
    #expect(model.session.conditions.mode == .single, "選択が推奨で上書きされている")
    #expect(model.session.conditions.modeRecommended == .dual)
  }

  @Test("部屋を広くすると推奨が変わり、選択にも反映される")
  func updatesModeWhenRecommendationChanges() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    model.session.room.widthM = 4
    model.session.room.depthM = 5
    model.session.room.ceiling = CeilingRecord(type: .flat, heightM: 2.5)
    await model.proceed()
    #expect(model.session.conditions.mode == .single)

    model.goBack()
    model.session.room.widthM = 10
    model.session.room.depthM = 10
    model.session.room.ceiling = CeilingRecord(type: .flat, heightM: 3.0)
    await model.proceed()
    #expect(model.session.conditions.mode == .dual)
  }

  @Test("チェックリストの確認済みの印が残る（spec 6.6）")
  func keepsCheckedItems() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    await model.proceed()
    await model.proceed()
    #expect(model.step == .phoneChecklist)
    for index in model.session.checklists.phone.indices {
      model.session.checklists.phone[index].isChecked = true
    }

    model.goBack()
    await model.proceed()
    let allChecked = model.session.checklists.phone.allSatisfy(\.isChecked)
    #expect(allChecked, "確認済みの印が消えている")
  }
}
