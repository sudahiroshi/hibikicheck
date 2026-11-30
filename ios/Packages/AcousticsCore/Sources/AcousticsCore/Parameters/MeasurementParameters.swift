import Foundation

/// 信号処理に関わるパラメータ一式（spec 4.2、5 章）。
///
/// 信号処理の型はこの値を受け取る形にし、周波数・時間・しきい値をコードに直書きしない（spec 16.1）。
/// 設定 JSON の `params` で項目ごとに上書きできる（spec 9.1）。
public struct MeasurementParameters: Equatable, Sendable {
  /// 励振信号と録音形式（spec 4.2）。
  public var signal: SignalParameters
  /// 端末上の解析（spec 5.1〜5.4）。
  public var analysis: AnalysisParameters
  /// 品質チェック（spec 5.5）。
  public var qualityCheck: QualityCheckParameters

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    signal: SignalParameters = .default,
    analysis: AnalysisParameters = .default,
    qualityCheck: QualityCheckParameters = .default
  ) {
    self.signal = signal
    self.analysis = analysis
    self.qualityCheck = qualityCheck
  }

  /// spec の初期値。
  public static let `default` = MeasurementParameters()
}

extension MeasurementParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case signal = "ess"
    case analysis
    case qualityCheck = "qc"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = MeasurementParameters.default
    self.init(
      signal: try container.value(.signal, fallback.signal),
      analysis: try container.value(.analysis, fallback.analysis),
      qualityCheck: try container.value(.qualityCheck, fallback.qualityCheck)
    )
  }
}
