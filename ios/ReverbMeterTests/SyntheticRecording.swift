import AcousticsCore
import Foundation

/// テスト用の合成録音を作る。
///
/// `/tools`（Julia）の合成データと同じ考え方で、帯域ごとに中心周波数の純音へ指数包絡を
/// かけたインパルス応答を作り、アプリの再生系列に通す。純音なので減衰曲線は指数関数
/// そのものになり、真値と厳密に比べられる。
enum SyntheticRecording {
  /// 既知の残響時間を持つ録音を作る。
  ///
  /// - Parameters:
  ///   - parameters: 測定のパラメータ（再生系列を作るのに使う）。
  ///   - reverberationTimes: 帯域ごとの真の残響時間 [s]（中心周波数 => T60）。
  ///   - impulseResponseDurationS: 合成インパルス応答の長さ。
  ///   - peak: 録音の正規化後のピーク（音割れ判定に掛からない値にする）。
  ///   - includesPreroll: 再生系列にプリロールを含めるか（2台モードは含まない。spec 4.9）。
  static func make(
    parameters: MeasurementParameters,
    reverberationTimes: [Double: Double],
    impulseResponseDurationS: Double = 2.0,
    peak: Float = 0.3,
    includesPreroll: Bool = true
  ) throws -> (recording: [Float], excitation: ExcitationSignal) {
    let excitation = try ExcitationSignal(parameters: parameters.signal)
    let sampleRate = parameters.signal.sampleRateHz
    let count = Int(impulseResponseDurationS * sampleRate)

    var impulseResponse = [Float](repeating: 0, count: count)
    for frequency in reverberationTimes.keys.sorted() {
      guard let reverberationTime = reverberationTimes[frequency] else { continue }
      for index in 0..<count {
        let time = Double(index) / sampleRate
        let envelope = pow(10.0, -3 * time / reverberationTime)
        impulseResponse[index] += Float(sin(2 * Double.pi * frequency * time) * envelope)
      }
    }

    var recording = try LinearConvolution.convolve(
      excitation.sequence(includesPreroll: includesPreroll), impulseResponse)
    let measured = recording.reduce(Float(0)) { max($0, abs($1)) }
    if measured > 0 {
      let scale = peak / measured
      for index in 0..<recording.count { recording[index] *= scale }
    }
    return (recording, excitation)
  }

  /// テストを短く保つための測定パラメータ。
  ///
  /// スイープ長は本番のままにする（短くすると励振帯域の下端に近い 250 Hz 帯で
  /// 時間分解能が足りず、T20 が数 % ずれる）。繰り返し回数と無音だけ short にする。
  static func parameters(repeats: Int = 1) -> MeasurementParameters {
    var parameters = MeasurementParameters.default
    parameters.signal.repeatCount = repeats
    parameters.signal.gapS = 1.5
    parameters.signal.prerollS = 0.3
    parameters.analysis.extraction = ImpulseResponseExtraction(prePeakS: 0.1, postPeakS: 2.0)
    return parameters
  }
}
