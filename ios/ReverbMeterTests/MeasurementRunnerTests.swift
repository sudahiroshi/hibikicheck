import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 測定フロー（spec 4.6〜4.8、6.9、6.10、7.2）。
@MainActor
@Suite("測定の進行")
struct MeasurementRunnerTests {
  private static let truth: [Double: Double] = [250: 0.70, 1000: 0.55, 4000: 0.35]

  /// 合成録音と、それを返す音声入出力を作る。
  private func makeAudioIO(
    parameters: MeasurementParameters, peak: Float = 0.3
  ) throws -> FileAudioIO {
    let synthetic = try SyntheticRecording.make(
      parameters: parameters, reverberationTimes: Self.truth, peak: peak)
    return FileAudioIO(
      signal: MultichannelSignal(
        mono: synthetic.recording, sampleRateHz: parameters.signal.sampleRateHz),
      fileName: "synthetic.wav")
  }

  private func makeRunner(
    peak: Float = 0.3,
    positionCount: Int = 2,
    countdownSeconds: Int = 0
  ) throws -> (runner: MeasurementRunner, store: FileSessionStore, directory: URL, sessionID: UUID)
  {
    var parameters = MeasurementParameters.default
    parameters.signal = SyntheticRecording.parameters(repeats: 3).signal
    parameters.analysis = SyntheticRecording.parameters().analysis

    var config = ConfigParameters()
    config.measurement = parameters
    config.countdownSeconds = countdownSeconds
    // 暗騒音は合成録音の長さに収める。
    config.noiseDurationS = 2.0

    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("measure-\(UUID().uuidString)", isDirectory: true)
    let store = FileSessionStore(rootDirectory: directory)
    let sessionID = UUID()
    let positions = (1...positionCount).map {
      MeasurementPosition(label: "P\($0)", role: .recorder, fx: 0.3, fy: 0.4)
    }

    let runner = MeasurementRunner(
      targets: MeasurementTarget.targets(for: .single, positions: positions),
      mode: .single,
      defaultMounting: .tripod,
      audioIO: try makeAudioIO(parameters: parameters, peak: peak),
      fileStore: MeasurementFileStore(sessionID: sessionID, store: store),
      parameters: parameters,
      config: config,
      analysisOptions: TakeAnalysisOptions(retainsVerificationData: true),
      idleTimer: MockIdleTimer(),
      configVersion: "test")
    return (runner, store, directory, sessionID)
  }

  /// 状態が条件を満たすまで待つ。
  private func wait(
    _ runner: MeasurementRunner, timeoutS: Double = 60,
    until condition: @MainActor (MeasurementRunner) -> Bool
  ) async throws {
    let deadline = Date().addingTimeInterval(timeoutS)
    while Date() < deadline {
      if condition(runner) { return }
      try await Task.sleep(for: .milliseconds(30))
    }
    Issue.record("状態が変わりませんでした（現在: \(runner.stage)）")
  }

  @Test("セッションを通すと spec 7.2 のファイルがそろう（plan 段階 5 の完了条件）")
  func completeSessionProducesFiles() async throws {
    let (runner, store, directory, sessionID) = try makeRunner(positionCount: 2)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }
    #expect(runner.volumeTest != nil, "音量テストが終わらない（\(runner.stage)）")

    runner.recordBackgroundNoise()
    try await wait(runner) { ($0.noise != nil && !$0.isBusy) || $0.stage.isFailed }
    #expect(runner.isSetupComplete)

    for index in 0..<2 {
      #expect(runner.currentIndex == index)
      runner.startTake()
      try await wait(runner) { ($0.stage == .takeFinished && !$0.isBusy) || $0.stage.isFailed }
      #expect(runner.stage == .takeFinished, "\(index) 番目のテイクで止まった（\(runner.stage)）")
      runner.setUserReportedNoise(false)
      runner.acceptTake()
    }
    #expect(runner.stage == .finished)

    // spec 7.2 のファイルがそろっている。
    let files = Set(
      try FileManager.default.contentsOfDirectory(
        at: try store.directory(for: sessionID), includingPropertiesForKeys: nil
      ).map(\.lastPathComponent))
    #expect(files.contains("voltest_1.wav"))
    #expect(files.contains("noise.wav"))
    for position in ["P1", "P2"] {
      #expect(files.contains("rec_\(position)_t1.wav"), "rec_\(position)_t1.wav が無い")
      #expect(files.contains("ir_\(position)_t1.wav"), "ir_\(position)_t1.wav が無い")
    }

    // 形式も spec 4.1、7.2 のとおり。
    let directoryURL = try store.directory(for: sessionID)
    let recording = try WaveFile.read(
      contentsOf: directoryURL.appendingPathComponent("rec_P1_t1.wav"))
    #expect(recording.channelCount == 1)
    #expect(recording.sampleRateHz == 48_000)
    let impulse = try WaveFile.read(
      contentsOf: directoryURL.appendingPathComponent("ir_P1_t1.wav"))
    #expect(impulse.channelCount == 4, "インパルス応答はスイープ 3 本と平均の 4ch")
  }

  @Test("セッションの記録に測定の結果が入る（spec 7.3）")
  func writesTakesToSession() async throws {
    let (runner, _, directory, _) = try makeRunner(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }
    runner.recordBackgroundNoise()
    try await wait(runner) { ($0.noise != nil && !$0.isBusy) || $0.stage.isFailed }
    runner.startTake()
    try await wait(runner) { ($0.stage == .takeFinished && !$0.isBusy) || $0.stage.isFailed }
    runner.setUserReportedNoise(false)
    runner.acceptTake()

    var session = Session(appVersion: "0.1.0", configVersion: "test", signal: .default)
    runner.apply(to: &session)

    #expect(session.takes.count == 1)
    let take = try #require(session.takes.first)
    #expect(take.position == "P1")
    #expect(take.takeNumber == 1)
    #expect(take.adopted)
    #expect(take.recordingFile == "rec_P1_t1.wav")
    #expect(take.impulseResponseFile == "ir_P1_t1.wav")
    #expect(take.userReportedNoise == false)
    #expect(take.mounting["recorder"]?.method == .tripod)
    #expect(take.results["T20"]?["1000"] != nil)
    #expect(session.noise?.file == "noise.wav")
    #expect(session.volumeTest.first?.file == "voltest_1.wav")
    #expect(session.summary?.t20Mean["1000"] != nil)

    // JSON にしても spec 7.3 のキーで出る。
    let data = try SessionCoding.encode(session)
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let takes = try #require(object["takes"] as? [[String: Any]])
    #expect(takes[0]["pos"] as? String == "P1")
    #expect(takes[0]["rec_file"] as? String == "rec_P1_t1.wav")
    #expect((takes[0]["qc"] as? [String: Any])?["result"] != nil)
  }

  @Test("再測定しても前のテイクは残り、採用は最後のテイクになる（spec 4.6）")
  func retakeKeepsPreviousTake() async throws {
    let (runner, _, directory, _) = try makeRunner(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }
    runner.startTake()
    try await wait(runner) { ($0.stage == .takeFinished && !$0.isBusy) || $0.stage.isFailed }
    runner.setUserReportedNoise(true)
    #expect(runner.shouldSuggestRetake, "雑音ありと答えたら再測定を勧める")

    runner.retake()
    try await wait(runner) { $0.takes.count == 2 || $0.stage.isFailed }

    #expect(runner.takes.count == 2)
    #expect(runner.takes[0].takeNumber == 1)
    #expect(runner.takes[1].takeNumber == 2)
    #expect(runner.takes[0].adopted == false, "前のテイクは採用しない")
    #expect(runner.takes[1].adopted, "最後のテイクを採用する")
    // ファイルは両方残す。
    #expect(runner.takes[0].recordingFile == "rec_P1_t1.wav")
    #expect(runner.takes[1].recordingFile == "rec_P1_t2.wav")
  }

  @Test("音割れしたらデジタル振幅を 6 dB 下げて測り直す（spec 4.8）")
  func volumeTestLowersAmplitudeWhenClipping() async throws {
    // ピークが大きい録音を返すと、毎回音割れと判定される。
    let (runner, _, directory, _) = try makeRunner(peak: 1.0)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }

    let outcome = try #require(runner.volumeTest)
    #expect(outcome.records.count == 3, "上限の 3 回まで試す")
    #expect(outcome.records[0].amplitudeDbfs == -1.0)
    #expect(outcome.records[1].amplitudeDbfs == -7.0)
    #expect(outcome.records[2].amplitudeDbfs == -13.0)
    #expect(outcome.advice.contains(.stillClipping))
  }

  @Test("録音が小さすぎれば案内を出す（spec 4.8）")
  func volumeTestWarnsWhenTooQuiet() async throws {
    let (runner, _, directory, _) = try makeRunner(peak: 0.001)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }

    let outcome = try #require(runner.volumeTest)
    #expect(outcome.advice.contains(.speakerBlocked))
    #expect(outcome.records.count == 1, "音割れでなければ 1 回で終わる")
  }

  @Test("設置方法は位置ごとに記録される（spec 4.5）")
  func mountingIsRecordedPerPosition() async throws {
    let (runner, _, directory, _) = try makeRunner(positionCount: 1)
    defer { try? FileManager.default.removeItem(at: directory) }

    runner.mountings["P1"] = MountingRecord(
      method: .furniture, heightM: nil, object: PlacementObject.adultDesk.rawValue,
      peopleInRoom: nil)
    runner.runVolumeTest()
    try await wait(runner) { ($0.volumeTest != nil && !$0.isBusy) || $0.stage.isFailed }
    runner.startTake()
    try await wait(runner) { ($0.stage == .takeFinished && !$0.isBusy) || $0.stage.isFailed }

    let take = try #require(runner.takes.first)
    #expect(take.mounting["recorder"]?.method == .furniture)
    #expect(take.mounting["recorder"]?.object == "adult_desk")
    // 椅子や机の上では直接音を除去する（spec 5.2）。
    #expect(take.directRemovalMs == 2.0)
  }

  @Test("ファイル名は spec 7.2 の規則に従う")
  func fileNames() {
    #expect(MeasurementFileNames.backgroundNoise == "noise.wav")
    #expect(MeasurementFileNames.volumeTest(attempt: 2) == "voltest_2.wav")
    #expect(MeasurementFileNames.recording(position: "M1S1", takeNumber: 3) == "rec_M1S1_t3.wav")
    #expect(
      MeasurementFileNames.impulseResponse(position: "P4", takeNumber: 1) == "ir_P4_t1.wav")

    // 送信するときは参加コードとセッション ID の先頭 8 文字を付ける。
    let sessionID = try! #require(UUID(uuidString: "ABCDEF01-2345-6789-ABCD-EF0123456789"))
    let name = MeasurementFileNames.uploadName(
      "rec_P1_t1.wav", participationCode: "TEST01", sessionID: sessionID)
    #expect(name == "TEST01_ABCDEF01_rec_P1_t1.wav")
  }
}

extension MeasurementRunner.Stage {
  /// 失敗・中止のいずれかか。
  var isFailed: Bool {
    if case .failed = self { return true }
    return false
  }
}
