import AcousticsCore
import Foundation

/// 音声の入出力（spec 4.10、15.4、16.1）。
///
/// マイク入力の実装、WAV ファイルを入力にする実装（spec 15.4）、2台モードで再生だけを
/// 相手の端末に任せる実装（spec 4.9）を差し替えられるようにするため、測定の進行は
/// この protocol だけに依存させる。
protocol AudioIO: Sendable {
  /// 録音・再生の準備（`AVAudioSession` の設定、入力の選択）を行う。
  func prepare() async throws -> AudioDeviceInfo

  /// 再生系列を鳴らしながら録音する（spec 4.6）。
  ///
  /// - Parameters:
  ///   - sequence: 再生する信号。
  ///   - tailS: 再生終了後も録音を続ける長さ [s]。
  func playAndRecord(_ sequence: PlaybackSequence, tailS: Double) async throws -> RecordedAudio

  /// 録音のみを行う（暗騒音の測定、spec 4.7）。
  func record(durationS: Double) async throws -> RecordedAudio

  /// 録音を始め、止めるまで続ける（2台モード、spec 4.9）。
  ///
  /// 再生の終わりを相手の端末から知らされてから録音を止めるために使う。
  func beginRecording() async throws -> any RecordingHandle

  /// システム音量（spec 4.8）。0.0〜1.0。
  var systemOutputVolume: Float { get async }

  /// 割り込みとルート変更の通知（spec 4.10）。受け取ったテイクは中止する。
  var events: AsyncStream<AudioIOEvent> { get }
}

/// 続いている録音を止めるための手（spec 4.9）。
protocol RecordingHandle: Sendable {
  /// 録音を止めて結果を返す。
  func finish() async throws -> RecordedAudio
}

/// 再生する系列（spec 4.6、4.9）。
///
/// 2台モードでは再生側が信号パラメータから同じ系列を作り直すので、標本そのものは
/// 端末間で送らない（spec 4.9）。そのため標本とパラメータの両方を持ち歩く。
struct PlaybackSequence: Sendable {
  /// 再生する標本（録音側が自分で鳴らす場合に使う）。
  var samples: [Float]
  /// 系列を作り直すためのパラメータ（2台モードで再生側へ送る）。
  var signal: SignalParameters
  /// プリロールを含むか（spec 4.9：再生側が鳴らす系列は含まない）。
  var includesPreroll: Bool

  /// 励振信号から作る。
  init(excitation: ExcitationSignal, includesPreroll: Bool) {
    self.samples = excitation.sequence(includesPreroll: includesPreroll)
    self.signal = excitation.parameters
    self.includesPreroll = includesPreroll
  }

  /// 各項目を指定して作る。
  init(samples: [Float], signal: SignalParameters, includesPreroll: Bool) {
    self.samples = samples
    self.signal = signal
    self.includesPreroll = includesPreroll
  }

  /// 再生に要する長さ [s]。
  var durationS: Double {
    guard signal.sampleRateHz > 0 else { return 0 }
    return Double(samples.count) / signal.sampleRateHz
  }
}

/// 2台モードの再生側の音声出力（spec 4.9、4.10）。
///
/// 再生側は録音しないので `AudioIO` とは別にする。音声データは保存も送信もしない。
protocol AudioPlayback: Sendable {
  /// 音声セッションを設定する。
  func prepare() async throws

  /// 系列を鳴らし、鳴り終わるまで待つ。
  func play(_ sequence: PlaybackSequence) async throws

  /// システム音量（spec 4.8：録音側へ報告する）。0.0〜1.0。
  var systemOutputVolume: Float { get async }
}

/// 録音された信号。
struct RecordedAudio: Equatable, Sendable {
  /// 正規化された振幅（−1.0〜1.0）。
  var samples: [Float]
  /// サンプリング周波数 [Hz]。
  var sampleRateHz: Double
  /// 録音を開始した時刻（spec 7.3 の `started_at`）。
  var startedAt: Date
}

/// 入力・出力の選択結果（spec 4.10、7.3 の `devices`）。
struct AudioDeviceInfo: Equatable, Sendable {
  /// 選択した入力のデータソース名（例：Bottom）。
  var inputDataSource: String?
  /// 選択した指向特性（例：Omnidirectional）。
  var polarPattern: String?
  /// 実際に使われたサンプリング周波数 [Hz]。
  var sampleRateHz: Double
}

/// 測定を中止すべき事象（spec 4.10）。
enum AudioIOEvent: Equatable, Sendable {
  /// 電話着信などの割り込みが始まった。
  case interruptionBegan
  /// 割り込みが終わった。
  case interruptionEnded
  /// イヤホンの接続などで経路が変わった。
  case routeChanged(reason: String)
}

/// 音声入出力の失敗。
enum AudioIOError: Error, Equatable {
  /// マイクの使用が許可されていない。
  case microphonePermissionDenied
  /// 要求した形式で録音できない（spec 4.1）。
  case formatUnavailable(description: String)
  /// 測定中に中断された。
  case interrupted
}
