import Foundation

/// 音声の入出力（spec 4.10、15.4、16.1）。
///
/// 実装は段階 2 で作る。マイク入力の実装と、WAV ファイルを入力にする実装（spec 15.4）を
/// 差し替えられるようにするため、測定の進行はこの protocol だけに依存させる。
protocol AudioIO: Sendable {
  /// 録音・再生の準備（`AVAudioSession` の設定、入力の選択）を行う。
  func prepare() async throws -> AudioDeviceInfo

  /// 再生系列を鳴らしながら録音する（spec 4.6）。
  ///
  /// - Parameters:
  ///   - sequence: 再生する信号（プリロールを含む）。
  ///   - tailS: 再生終了後も録音を続ける長さ [s]。
  func playAndRecord(sequence: [Float], tailS: Double) async throws -> RecordedAudio

  /// 録音のみを行う（暗騒音の測定、spec 4.7）。
  func record(durationS: Double) async throws -> RecordedAudio

  /// システム音量（spec 4.8）。0.0〜1.0。
  var systemOutputVolume: Float { get async }

  /// 割り込みとルート変更の通知（spec 4.10）。受け取ったテイクは中止する。
  var events: AsyncStream<AudioIOEvent> { get }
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
