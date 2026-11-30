#if DEV_TOOLS

  import AcousticsCore
  import Foundation

  /// 開発者向けの画面に必要な部品を組み立てる（spec 15.2）。
  ///
  /// 実装の選択（実機の音声入出力かファイル入力か）をここに集め、画面側は
  /// 受け取った `ViewModel` を表示するだけにする（spec 16.1）。
  struct DeveloperToolsFactory {
    /// いま有効な設定。
    let config: AppConfig

    /// 解析の指定。検証機能では方法比較と検証データを残す（spec 15.2、15.5）。
    private var analysisOptions: TakeAnalysisOptions {
      TakeAnalysisOptions(retainsVerificationData: true, includesPreroll: true)
    }

    /// 実機のマイクとスピーカーで測る単発測定。
    @MainActor
    func makeSingleMeasurementViewModel() -> SingleMeasurementViewModel {
      makeMeasurementViewModel(
        title: "単発測定",
        mode: .single,
        audioIO: DeviceAudioIO(
          configurator: AudioSessionConfigurator(
            sampleRateHz: config.params.measurement.signal.sampleRateHz)))
    }

    /// 指定した音声入出力で測る画面の `ViewModel`。
    @MainActor
    func makeMeasurementViewModel(
      title: String, mode: MeasurementMode, audioIO: any AudioIO
    ) -> SingleMeasurementViewModel {
      SingleMeasurementViewModel(
        title: title,
        mode: mode,
        audioIO: audioIO,
        runner: TakeRunner(
          parameters: config.params.measurement, analysisOptions: analysisOptions),
        deviceInfoProvider: SystemDeviceInfoProvider(),
        idleTimer: SystemIdleTimer(),
        countdownSeconds: config.params.countdownSeconds,
        configVersion: config.configVersion)
    }
  }

#endif
