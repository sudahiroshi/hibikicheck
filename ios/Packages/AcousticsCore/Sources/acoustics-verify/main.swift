import AcousticsCore
import Foundation

/// 録音 WAV を `AcousticsCore` で解析し、検証データ一式（spec 15.3）を書き出す開発用ツール。
///
/// パソコン側の独立検証（spec 15.6、`/tools` の Julia）に渡す入力を作るために使う。
/// アプリのファイル入力モード（spec 15.4）と同じ解析を、画面なしで実行する。
///
/// 使い方：
/// ```
/// swift run -c release acoustics-verify --recording rec.wav --out bundle [オプション]
/// ```

let usage = """
  使い方: acoustics-verify --recording <rec.wav> --out <出力ディレクトリ> [オプション]

  オプション:
    --mode single|dual          測定モード（既定: dual）
    --mounting tripod|furniture|handheld
                                設置方法（既定: tripod）。直接音を除去する窓を決める
    --params <params.json>      設定 JSON の params 部分（ess / analysis / qc）で既定値を上書き
    --no-preroll                録音側の系列にプリロールを含めない（2台モードの再生側）
    --app-version <文字列>      analysis.json に記録するアプリのバージョン（既定: dev）
    --config-version <文字列>   analysis.json に記録する設定のバージョン（既定: default）
  """

/// 引数を名前と値の組に分解する。
func parseArguments(_ arguments: [String]) throws -> [String: String] {
  var options: [String: String] = [:]
  var index = 0
  while index < arguments.count {
    let argument = arguments[index]
    guard argument.hasPrefix("--") else {
      throw CommandError.invalidArgument("予期しない引数: \(argument)")
    }
    let name = String(argument.dropFirst(2))
    if name == "no-preroll" {
      options[name] = "true"
      index += 1
      continue
    }
    guard index + 1 < arguments.count else {
      throw CommandError.invalidArgument("\(argument) に値がありません")
    }
    options[name] = arguments[index + 1]
    index += 2
  }
  return options
}

/// このツールが返す失敗。
enum CommandError: Error, CustomStringConvertible {
  case invalidArgument(String)
  case missingOption(String)

  var description: String {
    switch self {
    case .invalidArgument(let message): message
    case .missingOption(let name): "--\(name) を指定してください"
    }
  }
}

func value<T>(_ options: [String: String], _ name: String, _ convert: (String) -> T?) throws -> T? {
  guard let raw = options[name] else { return nil }
  guard let converted = convert(raw) else {
    throw CommandError.invalidArgument("--\(name) の値が不正です: \(raw)")
  }
  return converted
}

func run() throws {
  let options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
  guard let recordingPath = options["recording"] else {
    throw CommandError.missingOption("recording")
  }
  guard let outputPath = options["out"] else {
    throw CommandError.missingOption("out")
  }
  let mode = try value(options, "mode", MeasurementMode.init(rawValue:)) ?? .dual
  let mounting = try value(options, "mounting", MountingMethod.init(rawValue:)) ?? .tripod
  let includesPreroll = options["no-preroll"] == nil

  var parameters = MeasurementParameters.default
  if let parametersPath = options["params"] {
    let data = try Data(contentsOf: URL(fileURLWithPath: parametersPath))
    parameters = try JSONDecoder().decode(MeasurementParameters.self, from: data)
  }

  let recording = try WaveFile.read(contentsOf: URL(fileURLWithPath: recordingPath))
  guard recording.frameCount > 0 else {
    throw CommandError.invalidArgument("録音が空です: \(recordingPath)")
  }
  if recording.sampleRateHz != parameters.signal.sampleRateHz {
    FileHandle.standardError.write(
      Data(
        """
        警告: 録音のサンプリング周波数 \(recording.sampleRateHz) Hz が
        パラメータの \(parameters.signal.sampleRateHz) Hz と違います。

        """.utf8))
  }

  let excitation = try ExcitationSignal(parameters: parameters.signal)
  let analysis = try TakeAnalyzer.analyze(
    recording: recording.monoSamples, excitation: excitation, mode: mode, mounting: mounting,
    parameters: parameters,
    options: TakeAnalysisOptions(
      retainsVerificationData: true, includesPreroll: includesPreroll))

  let report = AnalysisReport(
    takeAnalysis: analysis,
    recordingSampleCount: recording.frameCount,
    parameters: parameters,
    versions: AnalysisReport.Versions(
      app: options["app-version"] ?? "dev", config: options["config-version"] ?? "default"))
  let bundle = try VerificationBundleBuilder.build(
    takeAnalysis: analysis, excitation: excitation, recording: recording.monoSamples,
    report: report)

  let directory = URL(fileURLWithPath: outputPath)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  try bundle.write(to: directory)

  print("検証データを書き出しました: \(directory.path)（\(bundle.files.count) ファイル）")
  print("品質チェック: \(analysis.quality.verdict.rawValue)")
  for band in analysis.bands {
    let value = band.value(of: .t20).map { String(format: "%.4f s", $0) } ?? "—"
    print("  \(band.band.key) Hz  励振 \(band.isExcited ? "○" : "×")  T20 \(value)")
  }
}

do {
  try run()
} catch let error as CommandError {
  FileHandle.standardError.write(Data("エラー: \(error)\n\n\(usage)\n".utf8))
  exit(1)
} catch {
  FileHandle.standardError.write(Data("エラー: \(error)\n".utf8))
  exit(1)
}
