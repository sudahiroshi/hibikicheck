import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 単発測定の進行（spec 4.6、15.2）。
@MainActor
@Suite("単発測定の進行")
struct SingleMeasurementViewModelTests {
  private func makeViewModel(
    audioIO: MockAudioIO,
    idleTimer: MockIdleTimer = MockIdleTimer(),
    countdownSeconds: Int = 0,
    parameters: MeasurementParameters = SyntheticRecording.parameters()
  ) -> SingleMeasurementViewModel {
    SingleMeasurementViewModel(
      title: "テスト",
      mode: .single,
      audioIO: audioIO,
      runner: TakeRunner(parameters: parameters),
      deviceInfoProvider: MockDeviceInfoProvider(),
      idleTimer: idleTimer,
      countdownSeconds: countdownSeconds,
      configVersion: "test")
  }

  /// 状態が指定の条件を満たすまで待つ。
  private func wait(
    for viewModel: SingleMeasurementViewModel,
    timeoutS: Double = 20,
    until condition: @MainActor (SingleMeasurementViewModel.State) -> Bool
  ) async throws {
    let deadline = Date().addingTimeInterval(timeoutS)
    while Date() < deadline {
      if condition(viewModel.state) { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    Issue.record("状態が変わりませんでした（現在: \(viewModel.state)）")
  }

  @Test("測定が終わると結果が得られる")
  func completesMeasurement() async throws {
    let parameters = SyntheticRecording.parameters()
    let synthetic = try SyntheticRecording.make(
      parameters: parameters, reverberationTimes: [1000: 0.55])
    let audioIO = MockAudioIO()
    audioIO.recordedSamples = synthetic.recording

    let idleTimer = MockIdleTimer()
    let viewModel = makeViewModel(audioIO: audioIO, idleTimer: idleTimer, parameters: parameters)
    #expect(viewModel.state == .idle)

    viewModel.start()
    try await wait(for: viewModel) { $0 == .finished || $0.isFailed }

    #expect(viewModel.state == .finished)
    #expect(viewModel.record != nil)
    #expect(viewModel.deviceInformation?.model == "iPhone00,0")
    #expect(viewModel.systemVolume == 1.0)
    // 再生系列が渡され、録音の延長も要求されている。
    #expect(audioIO.playedSequence.count == Int(parameters.signal.sequenceDurationS * 48_000))
    #expect((audioIO.requestedTailS ?? 0) > 0)
    // 測定中は自動ロックを無効にし、終わったら戻す（spec 4.10）。
    try await wait(for: viewModel) { _ in idleTimer.history == [true, false] }
    #expect(idleTimer.history == [true, false])
  }

  @Test("カウントダウンの間は残り秒数が表示される（spec 4.6）")
  func showsCountdown() async throws {
    let audioIO = MockAudioIO()
    audioIO.recordedSamples = [Float](repeating: 0, count: 48_000)
    let viewModel = makeViewModel(audioIO: audioIO, countdownSeconds: 3)

    viewModel.start()
    try await wait(for: viewModel) {
      if case .countdown(let remaining) = $0 { return remaining == 3 }
      return false
    }
    try await wait(for: viewModel) {
      if case .countdown(let remaining) = $0 { return remaining <= 2 }
      return $0 != .preparing
    }
    viewModel.cancel()
  }

  @Test("中止するとテイクが終わる")
  func cancelStopsTake() async throws {
    let audioIO = MockAudioIO()
    audioIO.recordingDurationS = 10
    audioIO.recordedSamples = [Float](repeating: 0, count: 48_000)
    let viewModel = makeViewModel(audioIO: audioIO)

    viewModel.start()
    try await wait(for: viewModel) { $0 == .measuring }
    viewModel.cancel()
    try await wait(for: viewModel) { $0.isFailed }

    #expect(viewModel.state == .failed(message: "測定を中止しました。"))
    #expect(viewModel.record == nil)
  }

  @Test("割り込みが起きるとテイクを中止する（spec 4.10）")
  func interruptionCancelsTake() async throws {
    let audioIO = MockAudioIO()
    audioIO.recordingDurationS = 10
    audioIO.recordedSamples = [Float](repeating: 0, count: 48_000)
    let viewModel = makeViewModel(audioIO: audioIO)

    viewModel.start()
    try await wait(for: viewModel) { $0 == .measuring }
    audioIO.send(.interruptionBegan)
    try await wait(for: viewModel) { $0.isFailed }

    #expect(viewModel.record == nil)
  }

  @Test("イヤホンの接続などで経路が変わってもテイクを中止する（spec 4.10）")
  func routeChangeCancelsTake() async throws {
    let audioIO = MockAudioIO()
    audioIO.recordingDurationS = 10
    audioIO.recordedSamples = [Float](repeating: 0, count: 48_000)
    let viewModel = makeViewModel(audioIO: audioIO)

    viewModel.start()
    try await wait(for: viewModel) { $0 == .measuring }
    audioIO.send(.routeChanged(reason: "newDeviceAvailable"))
    try await wait(for: viewModel) { $0.isFailed }

    #expect(viewModel.record == nil)
  }

  @Test("マイクが許可されていない場合は案内を出す")
  func permissionDeniedShowsGuidance() async throws {
    let audioIO = MockAudioIO()
    audioIO.prepareError = .microphonePermissionDenied
    let viewModel = makeViewModel(audioIO: audioIO)

    viewModel.start()
    try await wait(for: viewModel) { $0.isFailed }

    #expect(
      viewModel.state
        == .failed(message: "マイクの使用が許可されていません。設定アプリで許可してください。"))
  }

  @Test("測定前は検証データを書き出せない")
  func exportRequiresRecord() {
    let viewModel = makeViewModel(audioIO: MockAudioIO())
    viewModel.exportVerificationData()
    #expect(viewModel.exportedArchive == nil)
    #expect(viewModel.exportError != nil)
  }

  @Test("書き出す ZIP の名前は測定の時刻から作る")
  func archiveName() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let name = SingleMeasurementViewModel.archiveName(startedAt: date)
    #expect(name.hasPrefix("verification-"))
    #expect(name.count == "verification-20260101-000000".count)
  }
}

extension SingleMeasurementViewModel.State {
  /// 失敗・中止のいずれかか。
  var isFailed: Bool {
    if case .failed = self { return true }
    return false
  }
}
