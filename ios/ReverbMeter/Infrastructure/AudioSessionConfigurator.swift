import AVFoundation
import Foundation

/// `AVAudioSession` の設定（spec 4.10）。
///
/// カテゴリ `.playAndRecord`、モード `.measurement`、オプション `.defaultToSpeaker` を使う。
/// `.measurement` モードでは自動ゲイン・ノイズ抑制・エコー除去が無効になる。
/// `.voiceChat` など音声処理が入るモードは使わない。
///
/// 入力は内蔵マイク。利用できるなら下部のマイク（本体の下端）と無指向性を選び、
/// 選択結果を記録する（spec 7.3 の `devices.recorder`）。
struct AudioSessionConfigurator {
  /// 要求するサンプリング周波数 [Hz]（spec 4.1）。
  let sampleRateHz: Double
  /// 入出力バッファの長さの希望値 [s]。短くすると遅延が減るが負荷が上がる。
  let preferredBufferDurationS: Double

  /// 既定値で作る。
  init(sampleRateHz: Double = 48_000, preferredBufferDurationS: Double = 0.01) {
    self.sampleRateHz = sampleRateHz
    self.preferredBufferDurationS = preferredBufferDurationS
  }

  /// マイクの使用許可を求める。
  func requestPermission() async -> Bool {
    if AVAudioApplication.shared.recordPermission == .granted { return true }
    return await withCheckedContinuation { continuation in
      AVAudioApplication.requestRecordPermission { granted in
        continuation.resume(returning: granted)
      }
    }
  }

  /// セッションを設定して有効にし、選ばれた入力を返す。
  ///
  /// サンプリング周波数が要求どおりにならない場合は失敗させる。
  /// 測定値に影響するため、黙って別の周波数で録ることはしない。
  func activate() throws -> AudioDeviceInfo {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
      try session.setPreferredSampleRate(sampleRateHz)
      try session.setPreferredIOBufferDuration(preferredBufferDurationS)
      try session.setActive(true)
    } catch {
      throw AudioIOError.formatUnavailable(description: "音声セッションを設定できません: \(error)")
    }

    let selection = selectBuiltInMicrophone(session: session)

    guard abs(session.sampleRate - sampleRateHz) < 1 else {
      throw AudioIOError.formatUnavailable(
        description:
          "この端末では \(Int(sampleRateHz)) Hz で録音できません（実際は \(Int(session.sampleRate)) Hz）")
    }

    return AudioDeviceInfo(
      inputDataSource: selection.dataSource,
      polarPattern: selection.polarPattern,
      sampleRateHz: session.sampleRate)
  }

  /// セッションを解放する。
  func deactivate() {
    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
  }

  /// 内蔵マイクの下部データソースと無指向性を選ぶ（spec 4.10）。
  ///
  /// 選べない場合は要求せず、実際に選ばれた内容を返す。測定自体は続けられる。
  private func selectBuiltInMicrophone(
    session: AVAudioSession
  ) -> (dataSource: String?, polarPattern: String?) {
    guard let microphone = session.availableInputs?.first(where: { $0.portType == .builtInMic })
    else {
      return (nil, nil)
    }
    try? session.setPreferredInput(microphone)

    // 下端（マイク・スピーカー側）を向けて置くため、下部のマイクを使う。
    if let bottom = microphone.dataSources?.first(where: { $0.orientation == .bottom })
      ?? microphone.dataSources?.first(where: { $0.dataSourceName == "Bottom" })
    {
      if bottom.supportedPolarPatterns?.contains(.omnidirectional) == true {
        try? bottom.setPreferredPolarPattern(.omnidirectional)
      }
      try? microphone.setPreferredDataSource(bottom)
    }

    let selected = session.preferredInput?.selectedDataSource ?? microphone.selectedDataSource
    return (selected?.dataSourceName, selected?.selectedPolarPattern?.rawValue)
  }
}
