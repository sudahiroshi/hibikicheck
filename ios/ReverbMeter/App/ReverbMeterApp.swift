import SwiftUI

/// アプリの入口。
///
/// 外部とのやり取りを行う実装はここで作り、画面には protocol として渡す（spec 16.1）。
@main
struct ReverbMeterApp: App {
  private let configProvider: any ConfigProvider = BundledConfigProvider()

  var body: some Scene {
    WindowGroup {
      RootView(configProvider: configProvider)
    }
  }
}
