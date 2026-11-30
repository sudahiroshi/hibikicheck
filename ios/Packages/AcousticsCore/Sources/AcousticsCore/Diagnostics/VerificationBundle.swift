import Foundation

/// 検証データの 1 ファイル（spec 15.3）。
public struct VerificationFile: Equatable, Sendable {
  /// ファイル名。
  public let name: String
  /// 内容。
  public let data: Data

  /// 名前と内容を指定して作る。
  public init(name: String, data: Data) {
    self.name = name
    self.data = data
  }
}

/// テイクごとの検証データ一式（spec 15.3）。
///
/// ZIP にまとめて共有シートで書き出す処理は画面側（段階 2）で行う。
/// ここではファイルの中身だけを組み立てる。
public struct VerificationBundle: Equatable, Sendable {
  /// 含まれるファイル。
  public let files: [VerificationFile]

  /// ファイルの一覧を指定して作る。
  public init(files: [VerificationFile]) {
    self.files = files
  }

  /// ディレクトリに書き出す。
  public func write(to directory: URL) throws {
    for file in files {
      let url = directory.appendingPathComponent(file.name)
      do {
        try file.data.write(to: url, options: .atomic)
      } catch {
        throw AcousticsError.audioFileIO(path: url.path, reason: String(describing: error))
      }
    }
  }
}

/// 検証データを組み立てる（spec 15.3）。
public enum VerificationBundleBuilder {
  /// 減衰曲線 CSV の時間刻み [s]。
  ///
  /// 1 サンプルごとに書くとファイルが大きくなりすぎるため間引く。図を描くには十分な細かさ。
  public static let decaySampleIntervalS = 0.001

  /// テイクの解析結果から検証データを作る。
  ///
  /// - Parameters:
  ///   - takeAnalysis: 解析結果（`retainsVerificationData` を有効にして解析したもの）。
  ///   - excitation: 使った励振信号。
  ///   - recording: 生の録音。
  ///   - report: `analysis.json` の内容。
  public static func build(
    takeAnalysis: TakeAnalysis,
    excitation: ExcitationSignal,
    recording: [Float],
    report: AnalysisReport
  ) throws -> VerificationBundle {
    let sampleRate = excitation.parameters.sampleRateHz
    var files: [VerificationFile] = []

    func addWave(
      _ name: String, _ signal: MultichannelSignal, format: WaveFile.SampleFormat
    ) throws {
      files.append(VerificationFile(name: name, data: try WaveFile.encode(signal, format: format)))
    }

    // 実際に再生した系列と逆フィルタ。
    try addWave(
      "excitation.wav",
      MultichannelSignal(
        mono: excitation.sequence(includesPreroll: takeAnalysis.options.includesPreroll),
        sampleRateHz: sampleRate), format: .float32)
    try addWave(
      "inverse_filter.wav",
      MultichannelSignal(mono: excitation.inverseFilter, sampleRateHz: sampleRate),
      format: .float32)

    // 生の録音とインパルス応答。
    try addWave(
      "rec.wav", MultichannelSignal(mono: recording, sampleRateHz: sampleRate), format: .int24)
    try addWave("ir.wav", takeAnalysis.impulseResponses.multichannelSignal, format: .float32)
    if let verification = takeAnalysis.verification {
      try addWave(
        "ir_spectral.wav", verification.spectralImpulseResponses.multichannelSignal,
        format: .float32)
    }

    // 帯域ごとの信号（直接音除去の前と後）と減衰曲線。
    for analysis in takeAnalysis.bands {
      try addWave(
        "ir_band_\(analysis.band.key).wav",
        MultichannelSignal(
          channels: [analysis.filteredResponse, analysis.filteredResponseAfterRemoval],
          sampleRateHz: sampleRate), format: .float32)
      if let curve = analysis.decayCurve {
        files.append(
          VerificationFile(
            name: "decay_\(analysis.band.key).csv", data: decayCSV(curve)))
      }
    }

    files.append(VerificationFile(name: "analysis.json", data: try report.jsonData()))
    return VerificationBundle(files: files)
  }

  /// 減衰曲線を CSV にする。列は `time_s`, `level_db`。
  static func decayCSV(_ curve: DecayCurve) -> Data {
    var text = "time_s,level_db\n"
    let step = max(Int((decaySampleIntervalS * curve.sampleRateHz).rounded()), 1)
    var index = 0
    while index < curve.levelsDb.count {
      text += String(format: "%.6f,%.4f\n", curve.timeS(atIndex: index), curve.levelsDb[index])
      index += step
    }
    return Data(text.utf8)
  }
}
