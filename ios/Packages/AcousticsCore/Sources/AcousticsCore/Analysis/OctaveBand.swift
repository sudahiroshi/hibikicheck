import Foundation

/// オクターブバンド（spec 5.3）。
public struct OctaveBand: Hashable, Sendable, Comparable {
  /// 中心周波数 [Hz]。
  public let centerFrequencyHz: Double

  /// 中心周波数を指定して作る。
  public init(centerFrequencyHz: Double) {
    self.centerFrequencyHz = centerFrequencyHz
  }

  /// 下端 `fc / √2` [Hz]。
  public var lowerEdgeHz: Double { centerFrequencyHz / 2.0.squareRoot() }

  /// 上端 `fc · √2` [Hz]。
  public var upperEdgeHz: Double { centerFrequencyHz * 2.0.squareRoot() }

  /// 結果の記録に使うキー（中心周波数の整数表記、spec 7.3）。
  public var key: String { String(Int(centerFrequencyHz.rounded())) }

  /// 励振信号がこの帯域を十分に鳴らしているか（spec 5.3）。
  ///
  /// 帯域の下端が f1 以上、上端が f2 以下のときだけ有効とする。
  /// 初期値（f1 = 150 Hz、f2 = 16 kHz）では 125 Hz 帯が無効になる。
  public func isExcited(by signal: SignalParameters) -> Bool {
    lowerEdgeHz >= signal.startFrequencyHz && upperEdgeHz <= signal.endFrequencyHz
  }

  /// 中心周波数の小さい順に並べる。
  public static func < (lhs: OctaveBand, rhs: OctaveBand) -> Bool {
    lhs.centerFrequencyHz < rhs.centerFrequencyHz
  }
}

extension BandParameters {
  /// 設定された中心周波数から帯域の一覧を作る。
  public var bands: [OctaveBand] {
    centerFrequenciesHz.sorted().map(OctaveBand.init(centerFrequencyHz:))
  }

  /// 励振されている帯域だけを返す（spec 5.3）。
  public func excitedBands(signal: SignalParameters) -> [OctaveBand] {
    bands.filter { $0.isExcited(by: signal) }
  }
}
