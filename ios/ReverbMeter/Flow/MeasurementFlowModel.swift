import AcousticsCore
import Foundation
import Observation

/// 測定の進行（spec 6.0）。
///
/// 画面の遷移と入力の検証をここに集め、画面は表示と入力の受け渡しだけを行う（spec 16.1）。
/// 画面を進むごとに保存するので、アプリが終了しても途中から再開できる（spec 8.2）。
@MainActor
@Observable
final class MeasurementFlowModel {
  /// 現在の画面。
  private(set) var step: FlowStep
  /// 入力中のセッション。
  var session: Session
  /// 同意の確認：施設として同意している（spec 6.2）。
  var facilityApproved = false
  /// 同意の確認：データの取り扱いを確認した（spec 6.2）。
  var dataHandlingUnderstood = false
  /// 入力履歴（施設・部屋の選択候補）。
  private(set) var history = InputHistory()
  /// 電池残量（spec 6.6 の警告に使う）。
  private(set) var batteryLevel: Float?
  /// 保存に失敗した場合の文面。
  private(set) var saveError: String?
  /// 最後の画面まで進んだか。
  private(set) var isFinished = false
  /// 測定位置の確認（spec 4.4）。部屋と測定モードが決まってから作る。
  private(set) var positionPlanner: PositionPlanner?
  /// 測定の進行（spec 4.6〜4.8）。位置が決まってから作る。
  private(set) var measurementRunner: MeasurementRunner?

  /// 画面に出す文面。
  let texts: TextCatalog
  /// 設定のパラメータ。
  let parameters: ConfigParameters

  private let store: any SessionStore
  private let historyStore: any InputHistoryStoring
  private let deviceInfoProvider: any DeviceInfoProviding
  private let audioIOFactory: @Sendable () -> any AudioIO
  private let idleTimer: any IdleTimerControlling
  private let analysisOptions: TakeAnalysisOptions

  /// 依存をすべて指定して作る。
  init(
    session: Session,
    texts: TextCatalog,
    parameters: ConfigParameters,
    store: any SessionStore,
    historyStore: any InputHistoryStoring,
    deviceInfoProvider: any DeviceInfoProviding,
    audioIOFactory: @escaping @Sendable () -> any AudioIO = { DeviceAudioIO() },
    idleTimer: any IdleTimerControlling = SystemIdleTimer(),
    analysisOptions: TakeAnalysisOptions = TakeAnalysisOptions(
      retainsVerificationData: BuildEnvironment.isDevToolsEnabled),
    step: FlowStep = .overview
  ) {
    self.session = session
    self.texts = texts
    self.parameters = parameters
    self.store = store
    self.historyStore = historyStore
    self.deviceInfoProvider = deviceInfoProvider
    self.audioIOFactory = audioIOFactory
    self.idleTimer = idleTimer
    self.analysisOptions = analysisOptions
    self.step = step
  }

  /// 練習モードか（spec 6.14）。
  var isPractice: Bool { session.practice }

  /// 画面を開いたときの読み込み（履歴、端末の情報）。
  func load() async {
    history = await historyStore.load()
    if session.participationCode.isEmpty, let last = history.lastParticipationCode {
      session.participationCode = last
    }
    let information = await deviceInfoProvider.current()
    batteryLevel = information.batteryLevel
    if session.devices.recorder == nil {
      session.devices.recorder = RecorderDevice(
        model: information.model, ios: information.systemVersion, inputDataSource: nil,
        polarPattern: nil)
    }
  }

  // MARK: - 遷移

  /// いまの画面から次へ進めるか。
  var canProceed: Bool { isValid(step) }

  /// 前の画面へ戻れるか。
  var canGoBack: Bool { step.previous != nil }

  /// 指定した画面の入力が揃っているか。
  func isValid(_ step: FlowStep) -> Bool {
    switch step {
    case .overview:
      true
    case .consent:
      facilityApproved && dataHandlingUnderstood
        && parameters.participationCode.isValidFormat(session.participationCode)
    case .facility:
      session.facility.isComplete
    case .room:
      isRoomValid
    case .conditions:
      true
    case .phoneChecklist:
      Checklists.isComplete(session.checklists.phone)
    case .roomChecklist:
      Checklists.isComplete(session.checklists.room)
    case .positions:
      // すべての位置に回答があり、「測定できない」が残っていないこと（spec 4.4.3）。
      positionPlanner?.isConfirmed ?? false
    case .setup:
      // 音量テストと暗騒音が終わっていること（spec 6.9）。
      measurementRunner?.isSetupComplete ?? false
    case .measurement:
      // すべての位置の測定が終わっていること（spec 6.10）。
      measurementRunner?.stage == .finished
    case .postCheck, .results, .upload:
      true
    }
  }

  /// 次の画面へ進む。入力が揃っていなければ何もしない。
  func proceed() async {
    guard canProceed else { return }
    applySideEffects(leaving: step)
    if let next = step.next {
      step = next
    } else {
      isFinished = true
    }
    await persist()
  }

  /// 前の画面へ戻る。
  func goBack() {
    guard let previous = step.previous else { return }
    step = previous
  }

  /// 画面を離れるときに必要な更新。
  private func applySideEffects(leaving step: FlowStep) {
    switch step {
    case .room:
      // 部屋の容積から推奨モードを決める（spec 4.3、6.5）。
      //
      // 選択は利用者に任せるので、推奨が変わったときだけ選択に反映する。
      // 毎回上書きすると、測定条件で選び直してから部屋の画面に戻った選択が消えてしまう。
      let recommended = MeasurementConditions.recommendedMode(
        volumeM3: session.room.volumeM3, thresholdM3: parameters.modeDualVolumeM3)
      if recommended != session.conditions.modeRecommended {
        session.conditions.mode = recommended
      }
      session.conditions.modeRecommended = recommended
    case .roomChecklist:
      // 部屋と測定モードが決まったので、測定位置を用意する（spec 4.4.2）。
      preparePositionPlanner()
    case .positions:
      positionPlanner?.apply(to: &session)
      prepareMeasurementRunner()
    case .measurement:
      measurementRunner?.apply(to: &session)
    case .conditions:
      // 2台モードでは iPhone の準備チェックに項目が増える（spec 6.6）。
      // 戻ってきた場合に確認済みの印が消えないよう、既にある項目の状態は引き継ぐ。
      let existing = Dictionary(
        uniqueKeysWithValues: session.checklists.phone.map { ($0.key, $0.isChecked) })
      session.checklists.phone = Checklists.phoneItems(
        forDualMode: session.conditions.mode == .dual
      ).map { item in
        var restored = item
        restored.isChecked = existing[item.key] ?? false
        return restored
      }
    default:
      break
    }
  }

  /// セッションと進行状態を保存する（spec 8.2）。
  private func persist() async {
    saveError = nil
    guard !session.practice else { return }
    do {
      try await store.save(session, progress: isFinished ? nil : SessionProgress(step: step))
      await historyStore.record(session)
    } catch {
      saveError = "保存できませんでした。(\(error))"
    }
  }

  /// 測定位置を用意する（spec 4.4.2）。
  ///
  /// 部屋や測定モードを変えて戻ってきた場合は作り直す。
  func preparePositionPlanner() {
    if let existing = positionPlanner, existing.room == session.room,
      existing.mode == session.conditions.mode
    {
      return
    }
    positionPlanner = PositionPlanner(
      room: session.room, mode: session.conditions.mode, parameters: parameters.positioning)
  }

  /// 測定の進行を用意する（spec 6.9、6.10）。
  ///
  /// 練習モードでは端末に残さないよう、一時の場所へ保存する（spec 6.14）。
  func prepareMeasurementRunner() {
    guard measurementRunner == nil, let planner = positionPlanner else { return }
    let measurementStore: any SessionStore =
      session.practice
      ? FileSessionStore(
        rootDirectory: FileManager.default.temporaryDirectory
          .appendingPathComponent("practice-\(session.sessionID.uuidString)", isDirectory: true))
      : store
    measurementRunner = MeasurementRunner(
      positions: planner.positions,
      mode: session.conditions.mode,
      defaultMounting: session.conditions.defaultMounting,
      audioIO: audioIOFactory(),
      fileStore: MeasurementFileStore(sessionID: session.sessionID, store: measurementStore),
      parameters: parameters.measurement,
      config: parameters,
      analysisOptions: analysisOptions,
      idleTimer: idleTimer,
      configVersion: session.configVersion)
  }

  /// 位置の案内（spec 4.4.3）。
  func guidance(for position: MeasurementPosition) -> PositionGuidance {
    PositionGuidance(position: position, room: session.room, parameters: parameters.positioning)
  }

  // MARK: - 入力の検証（spec 6.4）

  /// 部屋の情報が揃っているか。
  var isRoomValid: Bool {
    roomValidationMessages.isEmpty
  }

  /// 部屋の情報で直すべき点（画面に出す）。
  var roomValidationMessages: [String] {
    var messages: [String] = []
    let limits = parameters.roomInput
    if session.room.name.trimmed.isEmpty {
      messages.append("部屋名を入力してください。")
    }
    if session.room.usage.needsFreeText, (session.room.usageOther ?? "").trimmed.isEmpty {
      messages.append("用途の内容を入力してください。")
    }
    if !limits.isValidDimension(session.room.widthM)
      || !limits.isValidDimension(session.room.depthM)
    {
      messages.append(
        "幅と奥行きは \(format(limits.dimensionRangeM.lowerBound))〜"
          + "\(format(limits.dimensionRangeM.upperBound)) m の範囲で入力してください。")
    }
    switch session.room.ceiling.type {
    case .flat:
      if !limits.isValidCeilingHeight(session.room.ceiling.heightM) {
        messages.append(ceilingRangeMessage(limits))
      }
    case .sloped:
      guard let maximum = session.room.ceiling.maximumM,
        let minimum = session.room.ceiling.minimumM
      else {
        messages.append("天井の最も高い所と最も低い所を入力してください。")
        break
      }
      if !limits.isValidCeilingHeight(maximum) || !limits.isValidCeilingHeight(minimum) {
        messages.append(ceilingRangeMessage(limits))
      } else if maximum < minimum {
        messages.append("天井の最も高い所は、最も低い所より高くしてください。")
      }
    }
    if session.room.shape == .notched {
      guard let notch = session.room.notch else {
        messages.append("切り欠きの大きさを入力してください。")
        return messages
      }
      if notch.widthM <= 0 || notch.depthM <= 0 {
        messages.append("切り欠きの幅と奥行きは 0 より大きくしてください。")
      } else if notch.widthM >= session.room.widthM || notch.depthM >= session.room.depthM {
        messages.append("切り欠きは部屋の幅・奥行きより小さくしてください。")
      }
    }
    return messages
  }

  private func ceilingRangeMessage(_ limits: RoomInputLimits) -> String {
    "天井の高さは \(format(limits.ceilingHeightRangeM.lowerBound))〜"
      + "\(format(limits.ceilingHeightRangeM.upperBound)) m の範囲で入力してください。"
  }

  private func format(_ value: Double) -> String {
    String(format: "%.1f", value)
  }

  // MARK: - 入力履歴（spec 6.3、6.4）

  /// この施設で過去に入力した部屋。
  var roomCandidates: [RoomHistoryEntry] {
    history.rooms(for: session.facility)
  }

  /// 履歴から部屋を選ぶ。同じ部屋として扱うため `room_id` を引き継ぐ（spec 6.4）。
  func selectRoom(_ entry: RoomHistoryEntry) {
    session.room.roomID = entry.roomID
    session.room.name = entry.name
    session.room.usage = entry.usage
  }

  /// 履歴から施設を選ぶ。
  func selectFacility(_ facility: Facility) {
    session.facility = facility
  }

  /// 電池残量が少ないか（spec 6.6）。
  var isBatteryLow: Bool {
    guard let batteryLevel else { return false }
    return batteryLevel < 0.2
  }
}
