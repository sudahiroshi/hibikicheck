import AcousticsCore
import Foundation
import Observation

/// 測定の進行（spec 4.6〜4.8、6.9、6.10）。
///
/// 音量テスト → 暗騒音 → 位置ごとのテイク、という流れを状態機械で表す（spec 16.1）。
/// 画面は状態を表示して操作を渡すだけにする。
@MainActor
@Observable
final class MeasurementRunner {
  /// 進行の状態。
  enum Stage: Equatable {
    /// 開始前。
    case idle
    /// 権限の確認と音声セッションの準備。
    case preparing
    /// 音量テスト中（spec 4.8）。
    case volumeTesting
    /// 暗騒音の録音中（spec 4.7）。
    case recordingNoise
    /// 測定できる状態。
    case ready
    /// 開始前のカウントダウン（spec 4.6）。
    case countdown(remainingSeconds: Int)
    /// 再生と録音。
    case measuring
    /// 解析と品質チェック。
    case analyzing
    /// テイクが終わり、結果を確認している。
    case takeFinished
    /// すべての位置が終わった。
    case finished
    /// 失敗・中止。
    case failed(message: String)
  }

  private(set) var stage: Stage = .idle

  /// 測定する位置（1台モードは P1〜P4）。
  let positions: [MeasurementPosition]
  /// 測定モード。
  let mode: MeasurementMode
  /// いま測定している位置の番号。
  private(set) var currentIndex = 0
  /// 位置ごとの設置方法（spec 4.5）。
  var mountings: [String: MountingRecord] = [:]
  /// 位置ごとのテイク（再測定すると増える。以前のテイクも残す。spec 4.6）。
  private(set) var takes: [TakeRecordJSON] = []
  /// 直前のテイクの解析結果。
  private(set) var lastTake: TakeRecord?
  /// 直前のテイクの記録。
  private(set) var lastRecord: TakeRecordJSON?
  /// 「測定中に目立った雑音がありましたか？」への答え（spec 4.6）。
  var userReportedNoise: Bool?

  /// 音量テストの結果（spec 4.8）。
  private(set) var volumeTest: VolumeTestRunner.Outcome?
  /// 暗騒音の記録（spec 4.7）。
  private(set) var noise: NoiseRecord?
  /// 端末の情報（spec 7.3）。
  private(set) var deviceInfo: AudioDeviceInfo?
  /// 検証データの書き出し先（`DEV_TOOLS` 有効時、spec 15.2）。
  private(set) var exportedArchive: URL?
  /// 検証データの書き出しに失敗した場合の文面。
  private(set) var exportError: String?

  private let audioIO: any AudioIO
  private let fileStore: any MeasurementFileStoring
  private let parameters: MeasurementParameters
  private let config: ConfigParameters
  private let analysisOptions: TakeAnalysisOptions
  private let idleTimer: any IdleTimerControlling
  private let configVersion: String

  private var task: Task<Void, Never>?
  private var eventTask: Task<Void, Never>?

  /// 依存をすべて指定して作る。
  init(
    positions: [MeasurementPosition],
    mode: MeasurementMode,
    defaultMounting: MountingMethod,
    audioIO: any AudioIO,
    fileStore: any MeasurementFileStoring,
    parameters: MeasurementParameters,
    config: ConfigParameters,
    analysisOptions: TakeAnalysisOptions,
    idleTimer: any IdleTimerControlling,
    configVersion: String
  ) {
    self.positions = positions
    self.mode = mode
    self.audioIO = audioIO
    self.fileStore = fileStore
    self.parameters = parameters
    self.config = config
    self.analysisOptions = analysisOptions
    self.idleTimer = idleTimer
    self.configVersion = configVersion
    for position in positions {
      // 位置の確認で「机の上に置ける」と答えた場合はそれを初期値にする（spec 4.4.3）。
      let method = position.mounting ?? defaultMounting
      mountings[position.label] = MountingRecord(method: method)
    }
  }

  // MARK: - 状態

  /// いま測定している位置。
  var currentPosition: MeasurementPosition? {
    positions.indices.contains(currentIndex) ? positions[currentIndex] : nil
  }

  /// 測定中で、ほかの操作を受け付けない状態か（spec 12）。
  var isBusy: Bool {
    switch stage {
    case .preparing, .volumeTesting, .recordingNoise, .countdown, .measuring, .analyzing: true
    case .idle, .ready, .takeFinished, .finished, .failed: false
    }
  }

  /// 音量テストと暗騒音が終わっているか（spec 6.9）。
  var isSetupComplete: Bool { volumeTest != nil && noise != nil }

  /// いまの位置で測ったテイクの数。
  var takeCountForCurrentPosition: Int {
    guard let label = currentPosition?.label else { return 0 }
    return takes.filter { $0.position == label }.count
  }

  /// 再測定を勧めるか（spec 4.6 の 6）。
  var shouldSuggestRetake: Bool {
    guard let analysis = lastTake?.analysis else { return false }
    return analysis.quality.verdict == .fail || userReportedNoise == true
  }

  // MARK: - 操作

  /// 音量テストを行う（spec 4.8）。
  func runVolumeTest() {
    run(stage: .volumeTesting) { [self] in
      if deviceInfo == nil { deviceInfo = try await audioIO.prepare() }
      let runner = VolumeTestRunner(
        parameters: parameters, volumeTest: config.volumeTest)
      volumeTest = try await runner.run(audioIO: audioIO, fileStore: fileStore)
      stage = isSetupComplete ? .ready : .idle
    }
  }

  /// 暗騒音を録音する（spec 4.7）。
  func recordBackgroundNoise() {
    run(stage: .recordingNoise) { [self] in
      if deviceInfo == nil { deviceInfo = try await audioIO.prepare() }
      let runner = BackgroundNoiseRunner(
        durationS: config.noiseDurationS, bands: parameters.analysis.bands)
      noise = try await runner.run(audioIO: audioIO, fileStore: fileStore)
      stage = isSetupComplete ? .ready : .idle
    }
  }

  /// いまの位置でテイクを 1 つ測る（spec 4.6）。
  func startTake() {
    guard let position = currentPosition else { return }
    userReportedNoise = nil
    exportedArchive = nil
    exportError = nil
    run(stage: .countdown(remainingSeconds: config.countdownSeconds)) { [self] in
      if deviceInfo == nil { deviceInfo = try await audioIO.prepare() }

      // カウントダウンの間に、入口側の壁際へ移動して静かにしてもらう（spec 4.6）。
      for remaining in stride(from: config.countdownSeconds, through: 1, by: -1) {
        try Task.checkCancellation()
        stage = .countdown(remainingSeconds: remaining)
        try await Task.sleep(for: .seconds(1))
      }
      try Task.checkCancellation()

      stage = .measuring
      let recorder = TakeRecorder(parameters: parameters, analysisOptions: analysisOptions)
      let mounting = mountings[position.label] ?? MountingRecord(method: .tripod)
      let outcome = try await recorder.record(
        audioIO: audioIO, fileStore: fileStore, position: position.label,
        takeNumber: takeCountForCurrentPosition + 1, mode: mode, mounting: mounting,
        systemVolume: volumeTest?.systemVolume ?? 1.0,
        amplitudeDbfs: volumeTest?.amplitudeDbfs ?? parameters.signal.amplitudeDbfs)

      try Task.checkCancellation()
      stage = .analyzing
      // 以前のテイクは残し、採用は最後のテイクにする（spec 4.6）。
      for index in takes.indices where takes[index].position == position.label {
        takes[index].adopted = false
      }
      takes.append(outcome.record)
      lastRecord = outcome.record
      lastTake = outcome.take
      stage = .takeFinished
    }
  }

  /// 雑音の有無の答えを記録する（spec 4.6 の 5）。
  func setUserReportedNoise(_ reported: Bool) {
    userReportedNoise = reported
    guard let label = lastRecord?.takeID else { return }
    for index in takes.indices where takes[index].takeID == label {
      takes[index].userReportedNoise = reported
    }
  }

  /// 同じ位置でもう一度測る（spec 4.6 の 6）。
  func retake() {
    stage = .ready
    startTake()
  }

  /// このテイクで確定し、次の位置へ進む。
  func acceptTake() {
    if currentIndex + 1 < positions.count {
      currentIndex += 1
      lastTake = nil
      lastRecord = nil
      userReportedNoise = nil
      stage = .ready
    } else {
      stage = .finished
    }
  }

  /// 測定を中止する。
  func cancel() {
    task?.cancel()
  }

  // MARK: - 記録（spec 7.3）

  /// セッションに結果を書き込む。
  func apply(to session: inout Session) {
    session.takes = takes
    session.noise = noise
    session.volumeTest = volumeTest?.records ?? []
    if let deviceInfo, let recorder = session.devices.recorder {
      session.devices.recorder = RecorderDevice(
        model: recorder.model, ios: recorder.ios,
        inputDataSource: deviceInfo.inputDataSource, polarPattern: deviceInfo.polarPattern)
    }
    if let amplitude = volumeTest?.amplitudeDbfs {
      session.signal.amplitudeDbfs = amplitude
    }
    session.summary = summary
  }

  /// 採用テイクから結果をまとめる（spec 5.6）。
  var summary: SummaryRecord {
    let adopted = takes.filter(\.adopted)
    let values = adopted.map { take -> [OctaveBand: Double] in
      let t20 = take.results[ReverberationTimeMetric.t20.rawValue] ?? [:]
      return Dictionary(
        uniqueKeysWithValues: t20.compactMap { key, value -> (OctaveBand, Double)? in
          guard let frequency = Double(key) else { return nil }
          return (OctaveBand(centerFrequencyHz: frequency), value)
        })
    }
    let result = SessionResultAggregator.summarize(adoptedTakeValues: values)
    return SummaryRecord(
      t20Mean: Dictionary(
        uniqueKeysWithValues: result.t20ByBand.map { ($0.key.key, $0.value) }),
      t20Mid: result.midFrequencyT20)
  }

  /// 検証データを ZIP にして書き出す（`DEV_TOOLS` 有効時、spec 15.2、15.3）。
  func exportVerificationData() {
    exportError = nil
    guard let take = lastTake, take.analysis.verification != nil else {
      exportError = "検証データがありません。"
      return
    }
    do {
      let report = AnalysisReport(
        takeAnalysis: take.analysis, recordingSampleCount: take.recording.samples.count,
        parameters: parameters,
        versions: AnalysisReport.Versions(
          app: BuildEnvironment.appVersion, config: configVersion))
      let bundle = try VerificationBundleBuilder.build(
        takeAnalysis: take.analysis, excitation: take.excitation,
        recording: take.recording.samples, report: report)
      let name = "verification-\(lastRecord?.position ?? "take")-t\(lastRecord?.takeNumber ?? 1)"
      exportedArchive = try VerificationArchive.makeZip(
        bundle: bundle, named: name, in: FileManager.default.temporaryDirectory)
    } catch {
      exportError = "検証データを書き出せませんでした。(\(error))"
    }
  }

  // MARK: - 実行の共通処理

  /// 指定した状態で処理を実行し、失敗と中止をまとめて扱う。
  private func run(stage initial: Stage, _ body: @escaping () async throws -> Void) {
    guard task == nil else { return }
    stage = initial
    startObservingAudioEvents()
    task = Task { [weak self] in
      await self?.idleTimer.setDisabled(true)
      do {
        try await body()
      } catch is CancellationError {
        self?.stage = .failed(message: "測定を中止しました。")
      } catch let error as AudioIOError {
        self?.stage = .failed(message: SingleMeasurementMessages.message(for: error))
      } catch {
        self?.stage = .failed(message: "測定できませんでした。(\(error))")
      }
      await self?.idleTimer.setDisabled(false)
      self?.task = nil
    }
  }

  /// 割り込みとルート変更を監視し、起きたら中止する（spec 4.10）。
  private func startObservingAudioEvents() {
    guard eventTask == nil else { return }
    eventTask = Task { [weak self, audioIO] in
      for await event in audioIO.events {
        guard let self else { return }
        switch event {
        case .interruptionBegan, .routeChanged:
          self.task?.cancel()
        case .interruptionEnded:
          break
        }
      }
    }
  }
}

/// 音声入出力の失敗を利用者向けの文面にする（spec 16.1：変換は表示層で行う）。
enum SingleMeasurementMessages {
  /// エラーに対応する文面。
  static func message(for error: AudioIOError) -> String {
    switch error {
    case .microphonePermissionDenied:
      "マイクの使用が許可されていません。設定アプリで許可してください。"
    case .formatUnavailable(let description):
      "この端末では測定できません。(\(description))"
    case .interrupted:
      "測定が中断されました。もう一度お試しください。"
    }
  }
}
