import Foundation

/// 信号処理の版（spec 7.3 の `dsp_version`）。
///
/// 計算方法を変えたときに上げる。記録した結果がどの実装によるものかを後から判別するために使う。
public enum AcousticsCoreVersion {
  /// いまの版。
  public static let current = "0.1.0"
}
