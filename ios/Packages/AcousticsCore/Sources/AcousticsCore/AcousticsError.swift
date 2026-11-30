import Foundation

/// 信号処理で起きる失敗（spec 16.1「エラーは型で表す」）。
///
/// 利用者向けの案内文への変換は表示層で行う。この型は文面を持たない。
public enum AcousticsError: Error, Equatable, Sendable {
  /// パラメータの値が不正（例：f1 ≥ f2、スイープ長が 0 以下）。
  case invalidParameter(name: String, reason: String)
  /// 扱えない音声形式（spec 4.1 と 15.4 の範囲外）。
  case unsupportedAudioFormat(description: String)
  /// 音声ファイルの読み書きに失敗した。
  case audioFileIO(path: String, reason: String)
  /// インパルス応答のピークを検出できず、切り出しができない（spec 5.1.3）。
  case impulseNotFound
  /// 解析に必要な長さのデータが無い。
  case insufficientData(required: Int, actual: Int)
}
