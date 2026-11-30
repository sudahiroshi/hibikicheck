import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 2台モード（spec 4.9、4.4.2、6.10、7.2、7.3）。
///
/// 端末間通信を `LoopbackPeerLink` で直結し、録音側と再生側の両方を同じテストの中で
/// 動かす。音声は合成録音を返すファイル入力なので、実機なしで手順を確かめられる。
@MainActor
@Suite("2台モード")
struct DualModeTests {
  private static let truth: [Double: Double] = [250: 0.70, 1000: 0.55, 4000: 0.35]

  /// 測定に使うパラメータ（テストを短く保つ）。
  private func makeParameters() -> MeasurementParameters {
    var parameters = MeasurementParameters.default
    parameters.signal = SyntheticRecording.parameters(repeats: 3).signal
    parameters.analysis = SyntheticRecording.parameters().analysis
    return parameters
  }

  /// 録音側と再生側をつないだ一式。
  private struct Harness {
    let runner: MeasurementRunner
    let player: PlayerModel
    let playback: MockAudioPlayback
    let recorderLink: LoopbackPeerLink
    let peerSession: PeerSession
    let store: FileSessionStore
    let directory: URL
    let sessionID: UUID
  }

  /// 2台モードの一式を作り、接続まで済ませる。
  private func makeHarness(positionCount: Int = 4) async throws -> Harness {
    let parameters = makeParameters()
    var config = ConfigParameters()
    config.measurement = parameters
    config.countdownSeconds = 0
    config.noiseDurationS = 2.0

    let recorderLink = LoopbackPeerLink(
      role: .recorder, me: PeerDevice(id: "rec", displayName: "録音側"))
    let playerLink = LoopbackPeerLink(
      role: .player,
      me: PeerDevice(id: "play", displayName: "再生側", model: "iPhone00,1", iosVersion: "17.2"))
    LoopbackPeerLink.pair(recorder: recorderLink, player: playerLink)

    let playback = MockAudioPlayback()
    let player = PlayerModel(
      session: PeerSession(link: playerLink, timeouts: config.peer),
      playback: playback,
      device: DeviceInformation(model: "iPhone00,1", systemVersion: "17.2", batteryLevel: 0.9),
      idleTimer: MockIdleTimer())
    await player.start()

    let peerSession = PeerSession(link: recorderLink, timeouts: config.peer)
    try await peerSession.start()
    try await waitUntil { !peerSession.peers.isEmpty }
    let found = try #require(peerSession.peers.first)
    try await peerSession.connect(to: found)

    // 2台モードでは再生側が鳴らすため、系列にプリロールは入らない（spec 4.9）。
    let synthetic = try SyntheticRecording.make(
      parameters: parameters, reverberationTimes: Self.truth, includesPreroll: false)
    let local = FileAudioIO(
      signal: MultichannelSignal(
        mono: synthetic.recording, sampleRateHz: parameters.signal.sampleRateHz),
      fileName: "synthetic.wav")

    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("dual-\(UUID().uuidString)", isDirectory: true)
    let store = FileSessionStore(rootDirectory: directory)
    let sessionID = UUID()
    let positions = InitialPositions.positions(for: .dual, parameters: PositioningParameters())

    let runner = MeasurementRunner(
      targets: Array(
        MeasurementTarget.targets(for: .dual, positions: positions).prefix(positionCount)),
      mode: .dual,
      defaultMounting: .tripod,
      audioIO: PeerAudioIO(local: local, session: peerSession, timeouts: config.peer),
      localAudioIO: local,
      fileStore: MeasurementFileStore(sessionID: sessionID, store: store),
      parameters: parameters,
      config: config,
      analysisOptions: TakeAnalysisOptions(
        retainsVerificationData: false, includesPreroll: false),
      idleTimer: MockIdleTimer(),
      configVersion: "test",
      peerSession: peerSession)

    return Harness(
      runner: runner, player: player, playback: playback, recorderLink: recorderLink,
      peerSession: peerSession, store: store, directory: directory, sessionID: sessionID)
  }

  /// 条件が満たされるまで待つ。
  ///
  /// 1 テイクに 4 秒ほどかかり、テストは並行して動くので、待ち時間は長めに取る。
  private func waitUntil(
    timeoutS: Double = 180, _ condition: @MainActor () -> Bool
  ) async throws {
    let deadline = Date().addingTimeInterval(timeoutS)
    while Date() < deadline {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(30))
    }
    Issue.record("条件が満たされませんでした")
  }

  /// 準備（音量テストと暗騒音）を済ませる。
  private func completeSetup(_ harness: Harness) async throws {
    harness.runner.runVolumeTest()
    try await waitUntil {
      (harness.runner.volumeTest != nil && !harness.runner.isBusy) || harness.runner.stage.isFailed
    }
    #expect(harness.runner.volumeTest != nil, "音量テストが終わらない（\(harness.runner.stage)）")
    harness.runner.recordBackgroundNoise()
    try await waitUntil {
      (harness.runner.noise != nil && !harness.runner.isBusy) || harness.runner.stage.isFailed
    }
    #expect(harness.runner.isSetupComplete)
  }

  @Test("測る順は spec 4.4.2 の 4 組になる")
  func pairsFollowSpecOrder() {
    let positions = InitialPositions.positions(for: .dual, parameters: PositioningParameters())
    let targets = MeasurementTarget.targets(for: .dual, positions: positions)
    #expect(targets.map(\.label) == ["M1S1", "M1S2", "M2S2", "M2S1"])
    #expect(targets.allSatisfy { $0.recorder.role == .recorder })
    #expect(targets.allSatisfy { $0.player?.role == .player })

    // 1台モードは位置をそのまま 1 つずつ測る。
    let single = InitialPositions.positions(for: .single, parameters: PositioningParameters())
    let singleTargets = MeasurementTarget.targets(for: .single, positions: single)
    #expect(singleTargets.map(\.label) == ["P1", "P2", "P3", "P4"])
    #expect(singleTargets.allSatisfy { $0.player == nil })
  }

  @Test("動かす端末だけを案内する（spec 6.10）")
  func movementTextNamesTheDeviceToMove() {
    let positions = InitialPositions.positions(for: .dual, parameters: PositioningParameters())
    let targets = MeasurementTarget.targets(for: .dual, positions: positions)

    #expect(targets[0].movementText(from: nil).contains("録音側を M1"))
    // M1S1 → M1S2 は再生側だけが動く。
    #expect(targets[1].movementText(from: targets[0]).contains("再生側を S2"))
    #expect(targets[1].movementText(from: targets[0]).contains("録音側はそのまま"))
    // M1S2 → M2S2 は録音側だけが動く。
    #expect(targets[2].movementText(from: targets[1]).contains("録音側を M2"))
    #expect(targets[2].movementText(from: targets[1]).contains("再生側はそのまま"))
  }

  @Test("spec 4.9 の手順どおりにやり取りする")
  func followsHandshakeOrder() async throws {
    let harness = try await makeHarness(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: harness.directory) }

    try await completeSetup(harness)
    harness.runner.startTake()
    try await waitUntil {
      (harness.runner.stage == .takeFinished && !harness.runner.isBusy)
        || harness.runner.stage.isFailed
    }
    #expect(harness.runner.stage == .takeFinished, "テイクで止まった（\(harness.runner.stage)）")

    // 録音側が送ったのは prepare → play（音量テストとテイクで 2 巡）。
    let kinds = harness.recorderLink.sent.map { message -> String in
      switch message {
      case .prepare: "prepare"
      case .play: "play"
      case .ready: "ready"
      case .done: "done"
      case .failed: "failed"
      }
    }
    #expect(kinds == ["prepare", "play", "prepare", "play"])

    // 再生側が鳴らした系列にはプリロールが入らない（spec 4.9）。
    #expect(harness.playback.played.count == 2)
    #expect(harness.playback.played.allSatisfy { !$0.includesPreroll })
    // 再生側は録音側が決めたデジタル振幅で鳴らす（spec 4.8）。
    let amplitude = try #require(harness.runner.volumeTest?.amplitudeDbfs)
    #expect(harness.playback.played[1].signal.amplitudeDbfs == amplitude)
  }

  @Test("セッションを通すと spec 7.2 のファイルが 4 組ぶんそろう")
  func completeSessionProducesPairFiles() async throws {
    let harness = try await makeHarness()
    defer { try? FileManager.default.removeItem(at: harness.directory) }

    try await completeSetup(harness)
    for index in 0..<4 {
      #expect(harness.runner.currentIndex == index)
      harness.runner.startTake()
      try await waitUntil {
        (harness.runner.stage == .takeFinished && !harness.runner.isBusy)
          || harness.runner.stage.isFailed
      }
      #expect(
        harness.runner.stage == .takeFinished, "\(index) 番目の組で止まった（\(harness.runner.stage)）")
      harness.runner.setUserReportedNoise(false)
      harness.runner.acceptTake()
    }
    #expect(harness.runner.stage == .finished)

    let files = Set(
      try FileManager.default.contentsOfDirectory(
        at: try harness.store.directory(for: harness.sessionID), includingPropertiesForKeys: nil
      ).map(\.lastPathComponent))
    for pair in ["M1S1", "M1S2", "M2S2", "M2S1"] {
      #expect(files.contains("rec_\(pair)_t1.wav"), "rec_\(pair)_t1.wav が無い")
      #expect(files.contains("ir_\(pair)_t1.wav"), "ir_\(pair)_t1.wav が無い")
    }
    #expect(files.contains("noise.wav"))
    #expect(files.contains("voltest_1.wav"))
  }

  @Test("記録に録音側と再生側の両方が入る（spec 7.3）")
  func recordsBothDevices() async throws {
    let harness = try await makeHarness(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: harness.directory) }

    harness.playback.volume = 0.75
    try await completeSetup(harness)
    harness.runner.mountings["M1"] = MountingRecord(method: .tripod, heightM: 1.2)
    harness.runner.mountings["S1"] = MountingRecord(method: .furniture, object: "adult_desk")
    harness.runner.startTake()
    try await waitUntil {
      (harness.runner.stage == .takeFinished && !harness.runner.isBusy)
        || harness.runner.stage.isFailed
    }
    harness.runner.setUserReportedNoise(false)
    harness.runner.acceptTake()

    var session = Session(appVersion: "0.1.0", configVersion: "test", signal: .default)
    session.devices.recorder = RecorderDevice(model: "iPhone00,0", ios: "17.0")
    harness.runner.apply(to: &session)

    let take = try #require(session.takes.first)
    #expect(take.position == "M1S1")
    #expect(take.mounting["recorder"]?.method == .tripod)
    #expect(take.mounting["player"]?.method == .furniture)
    #expect(take.mounting["player"]?.object == "adult_desk")
    #expect(take.systemVolume["player"] == 0.75, "再生側の音量を記録する（spec 4.8）")
    #expect(take.systemVolume["recorder"] != nil)
    #expect(session.devices.player?.model == "iPhone00,1")
    #expect(session.devices.player?.ios == "17.2")

    // JSON でも spec 7.3 のキーで出る。
    let data = try SessionCoding.encode(session)
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let takes = try #require(object["takes"] as? [[String: Any]])
    let mounting = try #require(takes[0]["mounting"] as? [String: Any])
    #expect(mounting["player"] != nil)
    let devices = try #require(object["devices"] as? [String: Any])
    #expect(devices["player"] != nil)
  }

  @Test("接続が切れたテイクは中止し、つなぎ直して測り直せる（spec 4.9）")
  func disconnectionAbortsTakeAndAllowsRetake() async throws {
    let harness = try await makeHarness(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: harness.directory) }

    try await completeSetup(harness)

    // 再生側の応答を遅らせ、その間に接続を切る。
    harness.playback.durationS = 5.0
    harness.runner.startTake()
    try await waitUntil { harness.runner.stage == .measuring }
    harness.recorderLink.simulateDisconnection()

    try await waitUntil { harness.runner.stage.isFailed }
    #expect(harness.runner.takes.isEmpty, "中止したテイクは記録しない")
    #expect(!harness.peerSession.isConnected)

    // つなぎ直せば同じ組を測り直せる。
    harness.playback.durationS = 0
    let found = try #require(harness.peerSession.peers.first)
    try await harness.peerSession.connect(to: found)
    try await waitUntil { harness.player.stage == .connected }

    harness.runner.startTake()
    try await waitUntil {
      (harness.runner.stage == .takeFinished && !harness.runner.isBusy)
        || harness.runner.stage.isFailed
    }
    #expect(harness.runner.stage == .takeFinished, "測り直せない（\(harness.runner.stage)）")
    #expect(harness.runner.takes.count == 1)
    #expect(harness.runner.takes[0].takeNumber == 1)
  }

  @Test("再生側は音声を保存せず、機種と iOS だけを返す（spec 4.9）")
  func playerReportsOnlyDeviceInformation() async throws {
    let harness = try await makeHarness(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: harness.directory) }

    try await completeSetup(harness)
    #expect(harness.player.playCount == 1, "音量テストで 1 回鳴らす")
    #expect(harness.player.stage == .connected)
    let peer = try #require(harness.peerSession.connectedPeer)
    #expect(peer.model == "iPhone00,1")
    #expect(peer.iosVersion == "17.2")
  }
}

/// 2台モードのフローへの組み込み（spec 4.9、6.5、6.6）。
@MainActor
@Suite("2台モードのフロー")
struct DualModeFlowTests {
  private func makeModel() -> (
    model: MeasurementFlowModel, link: LoopbackPeerLink, player: LoopbackPeerLink, directory: URL
  ) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("dualflow-\(UUID().uuidString)", isDirectory: true)
    let recorderLink = LoopbackPeerLink(
      role: .recorder, me: PeerDevice(id: "rec", displayName: "録音側"))
    let playerLink = LoopbackPeerLink(
      role: .player,
      me: PeerDevice(id: "play", displayName: "2台目", model: "iPhone00,1", iosVersion: "17.2"))
    LoopbackPeerLink.pair(recorder: recorderLink, player: playerLink)

    let model = MeasurementFlowModel(
      session: Session(appVersion: "0.1.0", configVersion: "t", signal: .default),
      texts: .default,
      parameters: ConfigParameters(),
      store: FileSessionStore(rootDirectory: directory),
      historyStore: FileInputHistoryStore(
        fileURL: directory.appendingPathComponent("history.json")),
      deviceInfoProvider: MockDeviceInfoProvider(),
      audioIOFactory: { MockAudioIO() },
      idleTimer: MockIdleTimer(),
      peerSessionFactory: { timeouts, _, _ in
        PeerSession(link: recorderLink, timeouts: timeouts)
      },
      step: .conditions)
    return (model, recorderLink, playerLink, directory)
  }

  @Test("つなぐと準備チェックが付き、再生側の端末が記録される（spec 6.6、7.3）")
  func connectingChecksTheItemAndRecordsDevice() async throws {
    let (model, _, _, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    model.session.conditions.mode = .dual
    model.session.checklists.phone = Checklists.phoneItems(forDualMode: true)
    #expect(!Checklists.isComplete(model.session.checklists.phone))

    await model.preparePeerSession()
    let deadline = Date().addingTimeInterval(10)
    while model.peerSession?.peers.isEmpty ?? true, Date() < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    let peer = try #require(model.peerSession?.peers.first)
    await model.connectPeer(to: peer)

    #expect(model.isPeerConnected)
    #expect(model.peerErrorMessage == nil)
    #expect(model.session.devices.player?.model == "iPhone00,1")
    #expect(model.session.devices.player?.ios == "17.2")
    let item = try #require(
      model.session.checklists.phone.first(where: {
        $0.key == Checklists.dualModePhoneItem.key
      }))
    #expect(item.isChecked, "接続したら準備チェックが付く（spec 6.6）")
  }

  @Test("1台モードに戻すと接続を終える（spec 4.9）")
  func switchingToSingleStopsTheConnection() async throws {
    let (model, _, _, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    model.session.conditions.mode = .dual
    await model.preparePeerSession()
    #expect(model.peerSession != nil)

    await model.stopPeerSession()
    #expect(model.peerSession == nil)
    #expect(!model.isPeerConnected)
  }
}
