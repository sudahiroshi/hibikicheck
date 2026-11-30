import Foundation

/// 励振信号（ESS）と録音形式のパラメータ（spec 4.1、4.2）。
///
/// すべて設定ファイルで変更できる（spec 9.1）。既定値は spec の初期値。
public struct SignalParameters: Equatable, Sendable {
  /// 開始周波数 f1 [Hz]。
  public var startFrequencyHz: Double
  /// 終了周波数 f2 [Hz]。
  public var endFrequencyHz: Double
  /// スイープ長 T [s]。
  public var sweepDurationS: Double
  /// 1テイクあたりのスイープの繰り返し回数。
  public var repeatCount: Int
  /// 各スイープ後の無音 [s]。
  public var gapS: Double
  /// 録音開始から最初のスイープまでの無音（プリロール）[s]。
  public var prerollS: Double
  /// 開始・終了にかけるハーフハン窓の長さ [ms]。
  public var fadeMs: Double
  /// デジタル振幅 [dBFS]。音量テスト（spec 4.8）で調整される。
  public var amplitudeDbfs: Double
  /// サンプリング周波数 [Hz]。
  public var sampleRateHz: Double
  /// 録音のビット深度（整数 PCM）。
  public var bitDepth: Int

  /// 各項目を指定して作る。省略した項目は spec の初期値になる。
  public init(
    startFrequencyHz: Double = 150,
    endFrequencyHz: Double = 16_000,
    sweepDurationS: Double = 4.0,
    repeatCount: Int = 3,
    gapS: Double = 3.0,
    prerollS: Double = 1.0,
    fadeMs: Double = 10,
    amplitudeDbfs: Double = -1.0,
    sampleRateHz: Double = 48_000,
    bitDepth: Int = 24
  ) {
    self.startFrequencyHz = startFrequencyHz
    self.endFrequencyHz = endFrequencyHz
    self.sweepDurationS = sweepDurationS
    self.repeatCount = repeatCount
    self.gapS = gapS
    self.prerollS = prerollS
    self.fadeMs = fadeMs
    self.amplitudeDbfs = amplitudeDbfs
    self.sampleRateHz = sampleRateHz
    self.bitDepth = bitDepth
  }

  /// spec 4.2 の初期値。
  public static let `default` = SignalParameters()

  /// 1テイクの再生系列の長さ [s]（プリロール＋（スイープ＋無音）× 繰り返し回数）。
  public var sequenceDurationS: Double {
    prerollS + Double(repeatCount) * (sweepDurationS + gapS)
  }
}

extension SignalParameters: Codable {
  private enum CodingKeys: String, CodingKey {
    case startFrequencyHz = "f1_hz"
    case endFrequencyHz = "f2_hz"
    case sweepDurationS = "sweep_s"
    case repeatCount = "repeats"
    case gapS = "gap_s"
    case prerollS = "preroll_s"
    case fadeMs = "fade_ms"
    case amplitudeDbfs = "amplitude_dbfs"
    case sampleRateHz = "sample_rate"
    case bitDepth = "bit_depth"
  }

  /// 設定 JSON は一部のキーだけを含むことがあるため、欠けている項目は既定値を残す（spec 9.1）。
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = SignalParameters.default
    self.init(
      startFrequencyHz: try container.value(.startFrequencyHz, fallback.startFrequencyHz),
      endFrequencyHz: try container.value(.endFrequencyHz, fallback.endFrequencyHz),
      sweepDurationS: try container.value(.sweepDurationS, fallback.sweepDurationS),
      repeatCount: try container.value(.repeatCount, fallback.repeatCount),
      gapS: try container.value(.gapS, fallback.gapS),
      prerollS: try container.value(.prerollS, fallback.prerollS),
      fadeMs: try container.value(.fadeMs, fallback.fadeMs),
      amplitudeDbfs: try container.value(.amplitudeDbfs, fallback.amplitudeDbfs),
      sampleRateHz: try container.value(.sampleRateHz, fallback.sampleRateHz),
      bitDepth: try container.value(.bitDepth, fallback.bitDepth)
    )
  }
}
