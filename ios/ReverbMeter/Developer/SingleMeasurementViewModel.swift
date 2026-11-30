#if DEV_TOOLS

  import AcousticsCore
  import Foundation
  import Observation

  /// 単発測定の画面の状態と操作（spec 15.2）。
  ///
  /// 測定の進行は状態機械で表す（spec 16.1）。音声入出力・端末情報・自動ロックは
  /// protocol 越しに扱うので、テストではモックに差し替えられる。
  @MainActor
  @Observable
  final class SingleMeasurementViewModel {
    /// 測定の進行（spec 4.6）。
    enum State: Equatable {
      /// 開始前。
      case idle
      /// 権限の確認と音声セッションの準備。
      case preparing
      /// 開始前のカウントダウン。
      case countdown(remainingSeconds: Int)
      /// 再生と録音。
      case measuring
      /// 解析と品質チェック。
      case analyzing
      /// 完了。
      case finished
      /// 失敗・中止。利用者向けの文面を持つ。
      case failed(message: String)
    }

    private(set) var state: State = .idle
    private(set) var record: TakeRecord?
    private(set) var deviceInformation: DeviceInformation?
    private(set) var systemVolume: Float?
    private(set) var exportedArchive: URL?
    private(set) var exportError: String?

    /// 設置方法。直接音を除去する時間窓が変わる（spec 5.2）。
    var mounting: MountingMethod = .tripod

    /// 画面の見出し。
    let title: String
    /// 測定モード。
    let mode: MeasurementMode

    private let audioIO: any AudioIO
    private let runner: TakeRunner
    private let deviceInfoProvider: any DeviceInfoProviding
    private let idleTimer: any IdleTimerControlling
    private let countdownSeconds: Int
    private let configVersion: String

    private var measurementTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?

    /// 依存をすべて指定して作る。
    init(
      title: String,
      mode: MeasurementMode = .single,
      audioIO: any AudioIO,
      runner: TakeRunner,
      deviceInfoProvider: any DeviceInfoProviding,
      idleTimer: any IdleTimerControlling,
      countdownSeconds: Int,
      configVersion: String
    ) {
      self.title = title
      self.mode = mode
      self.audioIO = audioIO
      self.runner = runner
      self.deviceInfoProvider = deviceInfoProvider
      self.idleTimer = idleTimer
      self.countdownSeconds = countdownSeconds
      self.configVersion = configVersion
    }

    /// 測定を始める。
    func start() {
      guard measurementTask == nil else { return }
      exportedArchive = nil
      exportError = nil
      startObservingAudioEvents()
      measurementTask = Task { [weak self] in
        await self?.runMeasurement()
        self?.measurementTask = nil
      }
    }

    /// 測定を中止する。画面を離れるときにも呼ぶ。
    func cancel() {
      measurementTask?.cancel()
      eventTask?.cancel()
      eventTask = nil
    }

    private func runMeasurement() async {
      await idleTimer.setDisabled(true)
      defer { Task { await idleTimer.setDisabled(false) } }

      do {
        state = .preparing
        deviceInformation = await deviceInfoProvider.current()

        // カウントダウンの間に、入口側の壁際へ移動して静かにしてもらう（spec 4.6）。
        for remaining in stride(from: countdownSeconds, through: 1, by: -1) {
          try Task.checkCancellation()
          state = .countdown(remainingSeconds: remaining)
          try await Task.sleep(for: .seconds(1))
        }
        try Task.checkCancellation()

        systemVolume = await audioIO.systemOutputVolume
        state = .measuring
        let result = try await runner.run(audioIO: audioIO, mode: mode, mounting: mounting)

        try Task.checkCancellation()
        state = .analyzing
        record = result
        state = .finished
      } catch is CancellationError {
        state = .failed(message: "測定を中止しました。")
      } catch let error as AudioIOError {
        state = .failed(message: Self.message(for: error))
      } catch {
        state = .failed(message: "測定できませんでした。(\(error))")
      }
      eventTask?.cancel()
      eventTask = nil
    }

    /// 割り込みとルート変更を監視し、起きたらテイクを中止する（spec 4.10）。
    private func startObservingAudioEvents() {
      guard eventTask == nil else { return }
      eventTask = Task { [weak self, audioIO] in
        for await event in audioIO.events {
          guard let self else { return }
          switch event {
          case .interruptionBegan, .routeChanged:
            self.measurementTask?.cancel()
          case .interruptionEnded:
            break
          }
        }
      }
    }

    /// 検証データを ZIP にして書き出す（spec 15.3）。
    func exportVerificationData() {
      exportError = nil
      guard let record else {
        exportError = "測定結果がありません。"
        return
      }
      do {
        let report = AnalysisReport(
          takeAnalysis: record.analysis,
          recordingSampleCount: record.recording.samples.count,
          parameters: runner.parameters,
          versions: AnalysisReport.Versions(
            app: BuildEnvironment.appVersion, config: configVersion))
        let bundle = try VerificationBundleBuilder.build(
          takeAnalysis: record.analysis, excitation: record.excitation,
          recording: record.recording.samples, report: report)
        let name = Self.archiveName(startedAt: record.recording.startedAt)
        exportedArchive = try VerificationArchive.makeZip(
          bundle: bundle, named: name, in: FileManager.default.temporaryDirectory)
      } catch {
        exportError = "検証データを書き出せませんでした。(\(error))"
      }
    }

    /// 書き出す ZIP の名前。測定の時刻で区別できるようにする。
    static func archiveName(startedAt: Date) -> String {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyyMMdd-HHmmss"
      return "verification-\(formatter.string(from: startedAt))"
    }

    /// エラーを利用者向けの文面にする（spec 16.1：変換は表示層で行う）。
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

#endif
