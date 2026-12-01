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
  /// 2台モードの接続（spec 4.9）。2台モードを選んでから作る。
  private(set) var peerSession: PeerSession?
  /// 接続の失敗を伝える文面。
  private(set) var peerErrorMessage: String?
  /// 参加コードの照合結果（spec 6.2）。照合できていなければ `nil`。
  private(set) var codeVerification: CodeVerification?
  /// `codeVerification` がどのコードに対する結果か。
  private(set) var verifiedCode: String?
  /// 参加コードを照合中か。
  private(set) var isVerifyingCode = false

  /// 画面に出す文面。
  let texts: TextCatalog
  /// 設定のパラメータ。
  let parameters: ConfigParameters

  private let store: any SessionStore
  /// 送信のまとめ役（spec 6.13）。送信しない場面（練習モード、テスト）では `nil`。
  private let uploadCenter: UploadCenter?
  private let historyStore: any InputHistoryStoring
  private let deviceInfoProvider: any DeviceInfoProviding
  private let audioIOFactory: @Sendable () -> any AudioIO
  private let idleTimer: any IdleTimerControlling
  private let analysisOptions: TakeAnalysisOptions
  private let peerSessionFactory:
    @MainActor (PeerTimeouts, DeviceInformation, String) -> PeerSession

  /// 依存をすべて指定して作る。
  init(
    session: Session,
    texts: TextCatalog,
    parameters: ConfigParameters,
    store: any SessionStore,
    historyStore: any InputHistoryStoring,
    deviceInfoProvider: any DeviceInfoProviding,
    uploadCenter: UploadCenter? = nil,
    audioIOFactory: @escaping @Sendable () -> any AudioIO = { DeviceAudioIO() },
    idleTimer: any IdleTimerControlling = SystemIdleTimer(),
    analysisOptions: TakeAnalysisOptions = TakeAnalysisOptions(
      retainsVerificationData: BuildEnvironment.isDevToolsEnabled),
    peerSessionFactory:
      @escaping @MainActor (PeerTimeouts, DeviceInformation, String) ->
      PeerSession = MeasurementFlowModel.makeMultipeerSession,
    step: FlowStep = .overview
  ) {
    self.session = session
    self.texts = texts
    self.parameters = parameters
    self.store = store
    self.uploadCenter = uploadCenter
    self.historyStore = historyStore
    self.deviceInfoProvider = deviceInfoProvider
    self.audioIOFactory = audioIOFactory
    self.idleTimer = idleTimer
    self.analysisOptions = analysisOptions
    self.peerSessionFactory = peerSessionFactory
    self.step = step
  }

  /// 練習モードの一時の保存先（spec 6.14）。
  ///
  /// 端末に残さないので、Application Support ではなく一時ディレクトリに置く。
  static func practiceDirectory(for sessionID: UUID) -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "\(practiceDirectoryPrefix)\(sessionID.uuidString)",
        isDirectory: true)
  }

  /// 練習モードの一時ディレクトリの接頭辞。
  static let practiceDirectoryPrefix = "practice-"

  /// 練習モードのデータを消す（spec 6.14 の「終了時にデータを破棄する」）。
  ///
  /// 練習モードでなければ何もしない。
  func discardPracticeData() {
    guard session.practice else { return }
    try? FileManager.default.removeItem(at: Self.practiceDirectory(for: session.sessionID))
  }

  /// 残っている練習モードのデータをすべて消す。
  ///
  /// 測定の途中でアプリが終わると `discardPracticeData()` が呼ばれないので、
  /// 次の起動で片付ける。
  static func removeAllPracticeData() {
    let manager = FileManager.default
    let contents =
      (try? manager.contentsOfDirectory(
        at: manager.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
    for url in contents where url.lastPathComponent.hasPrefix(practiceDirectoryPrefix) {
      try? manager.removeItem(at: url)
    }
  }

  /// 実機で使う接続（spec 4.9）。
  @MainActor
  static func makeMultipeerSession(
    timeouts: PeerTimeouts, device: DeviceInformation, displayName: String
  ) -> PeerSession {
    PeerSession(
      link: MultipeerLink(role: .recorder, device: device, displayName: displayName),
      timeouts: timeouts)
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
        // サーバーが「登録されていない」と答えた場合は進ませない。
        // 照合できなかった場合（オフライン）は形式だけで進む（spec 6.2）。
        && !isCodeRejected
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
    await applySideEffects(leaving: step)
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
  private func applySideEffects(leaving step: FlowStep) async {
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
      await prepareMeasurementRunner()
    case .measurement:
      measurementRunner?.apply(to: &session)
    case .results:
      // 結果を確認したら保存して送信を始める（spec 6.13）。
      // 先に保存しておかないと、キューが読む session.json が古いままになる。
      await persist()
      await startUpload()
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

  /// 参加コードが「登録されていない」と分かっているか（spec 6.2）。
  var isCodeRejected: Bool {
    verifiedCode == session.participationCode.trimmed && codeVerification?.isValid == false
  }

  /// 照合できた施設名（spec 6.2）。確認の材料として画面に出す。
  var verifiedFacilityName: String? {
    guard verifiedCode == session.participationCode.trimmed else { return nil }
    return codeVerification?.facilityName
  }

  /// 参加コードをサーバーで照合する（spec 6.2）。
  ///
  /// オフラインなどで照合できない場合は結果を残さず、形式チェックだけで先へ進む。
  func verifyParticipationCode() async {
    let code = session.participationCode.trimmed
    guard parameters.participationCode.isValidFormat(code) else { return }
    guard code != verifiedCode else { return }
    isVerifyingCode = true
    let result = await uploadCenter?.verifyCode(code)
    isVerifyingCode = false
    guard let result else { return }
    codeVerification = result
    verifiedCode = code
    // 登録済みなら施設名を埋めておく（spec 6.3 の入力の手間を減らす）。
    // 入力済みのものは上書きしない。利用者が直した名前を消さないため。
    if result.isValid, let name = result.facilityName, !name.isEmpty,
      session.facility.name.trimmed.isEmpty
    {
      session.facility.name = name
    }
  }

  /// 送信の進み具合（spec 6.13）。まだ送信待ちに入っていなければ `nil`。
  var uploadProgress: UploadProgress? { uploadCenter?.progress[session.sessionID] }

  /// 送信待ちに入れる（spec 6.13）。
  ///
  /// 練習モードでは何もしない（spec 6.14）。
  private func startUpload() async {
    guard !session.practice, let uploadCenter else { return }
    await uploadCenter.enqueue(session, fileNames: audioFileNames())
  }

  /// 送るファイル（音声のみ。`session.json` は `uploadSession` で送る）。
  private func audioFileNames() -> [String] {
    guard let directory = try? store.directory(for: session.sessionID),
      let contents = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil)
    else { return [] }
    return contents.map(\.lastPathComponent)
      .filter { $0.lowercased().hasSuffix(".wav") }
      .sorted()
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
  func prepareMeasurementRunner() async {
    guard measurementRunner == nil, let planner = positionPlanner else { return }
    // 2台モードでは必ず再生側に鳴らしてもらう。つながっていなければ測定が失敗し、
    // 画面に「つなぎ直す」が出る（spec 4.9）。黙って1台で鳴らすことはしない。
    if session.conditions.mode == .dual { await preparePeerSession() }
    let measurementStore: any SessionStore =
      session.practice
      ? FileSessionStore(rootDirectory: Self.practiceDirectory(for: session.sessionID))
      : store
    let mode = session.conditions.mode
    let local = audioIOFactory()
    // 2台モードでは再生を相手に任せる（spec 4.9）。
    var audioIO: any AudioIO = local
    var options = analysisOptions
    if mode == .dual, let peerSession {
      audioIO = PeerAudioIO(local: local, session: peerSession, timeouts: parameters.peer)
      // 再生側が鳴らす系列にプリロールは入らない（spec 4.9）。
      options.includesPreroll = false
    }
    measurementRunner = MeasurementRunner(
      targets: MeasurementTarget.targets(for: mode, positions: planner.positions),
      mode: mode,
      defaultMounting: session.conditions.defaultMounting,
      audioIO: audioIO,
      localAudioIO: local,
      fileStore: MeasurementFileStore(sessionID: session.sessionID, store: measurementStore),
      parameters: parameters.measurement,
      config: parameters,
      analysisOptions: options,
      idleTimer: idleTimer,
      configVersion: session.configVersion,
      peerSession: mode == .dual ? peerSession : nil)
  }

  // MARK: - 2台モードの接続（spec 4.9）

  /// つながっているか。
  var isPeerConnected: Bool { peerSession?.isConnected ?? false }

  /// 接続を用意して探索を始める。すでに用意してあれば何もしない。
  func preparePeerSession() async {
    guard peerSession == nil else { return }
    let device = await deviceInfoProvider.current()
    let displayName = await deviceInfoProvider.displayName()
    let created = peerSessionFactory(parameters.peer, device, displayName)
    peerSession = created
    do {
      try await created.start()
    } catch let error as PeerLinkError {
      peerErrorMessage = error.message
    } catch {
      peerErrorMessage = "2台目を探せませんでした。(\(error))"
    }
  }

  /// 相手に接続する。つながれば準備チェックの項目を確認済みにする（spec 6.6）。
  func connectPeer(to peer: PeerDevice) async {
    guard let peerSession else { return }
    peerErrorMessage = nil
    do {
      try await peerSession.connect(to: peer)
      applyConnectedPeer()
    } catch let error as PeerLinkError {
      peerErrorMessage = error.message
    } catch {
      peerErrorMessage = "2台目につなげませんでした。(\(error))"
    }
  }

  /// 接続を終える（1台モードに切り替えた場合など）。
  func stopPeerSession() async {
    guard let peerSession else { return }
    await peerSession.stop()
    self.peerSession = nil
    peerErrorMessage = nil
  }

  /// つながった相手を記録し、準備チェックに反映する。
  private func applyConnectedPeer() {
    guard let peer = peerSession?.connectedPeer else { return }
    session.devices.player = PlayerDevice(
      model: peer.model ?? peer.displayName, ios: peer.iosVersion ?? "")
    if let index = session.checklists.phone.firstIndex(
      where: { $0.key == Checklists.dualModePhoneItem.key })
    {
      session.checklists.phone[index].isChecked = true
    }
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
