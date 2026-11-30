import Foundation
import UIKit

/// 端末の情報（spec 7.3 の `devices`、spec 6.6 の電池残量の確認）。
struct DeviceInformation: Equatable, Sendable {
  /// 機種の識別子（例：iPhone15,3）。
  var model: String
  /// iOS のバージョン。
  var systemVersion: String
  /// 電池残量（0.0〜1.0）。取得できない場合は `nil`。
  var batteryLevel: Float?
}

/// 端末の情報を取る窓口（spec 16.1）。テストではモックに差し替える。
protocol DeviceInfoProviding: Sendable {
  /// いまの端末の情報。
  func current() async -> DeviceInformation
}

/// 実機から取る実装。
struct SystemDeviceInfoProvider: DeviceInfoProviding {
  func current() async -> DeviceInformation {
    await MainActor.run {
      let device = UIDevice.current
      if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
      // 取得できないときは -1 が返る。
      let level = device.batteryLevel
      return DeviceInformation(
        model: Self.modelIdentifier(),
        systemVersion: device.systemVersion,
        batteryLevel: level < 0 ? nil : level)
    }
  }

  /// 機種の識別子を `uname` から取る。
  ///
  /// `UIDevice.model` は「iPhone」としか返さないため、機種ごとの比較には使えない。
  static func modelIdentifier() -> String {
    var info = utsname()
    uname(&info)
    let machine = withUnsafeBytes(of: &info.machine) { raw in
      raw.prefix { $0 != 0 }.map { UInt8($0) }
    }
    return String(decoding: machine, as: UTF8.self)
  }
}
